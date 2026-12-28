import json
import signal
import threading
import time
from urllib.request import Request, urlopen
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.api.db import connect
from app.common.config import client, completed, execute, log, setting, upload
from app.worker.tasks import csv_aggregate, image_resize, monte_carlo

shutdown = threading.Event()


def instance():
    base = "http://169.254.169.254/latest/"
    token = (
        urlopen(
            Request(
                base + "api/token",
                method="PUT",
                headers={"X-aws-ec2-metadata-token-ttl-seconds": "60"},
            ),
            timeout=3,
        )
        .read()
        .decode()
    )
    return (
        urlopen(
            Request(
                base + "meta-data/instance-id",
                headers={"X-aws-ec2-metadata-token": token},
            ),
            timeout=3,
        )
        .read()
        .decode()
    )


def heartbeat(stop, uid, claim, receipt):
    while not stop.wait(20):
        try:
            with connect() as db:
                if not db.execute(
                    "UPDATE tasks SET heartbeat_at=now() WHERE id=%s AND claim=%s AND status='running'",
                    (uid, claim),
                ).rowcount:
                    return
            if receipt["QueueUrl"] != "postgres":
                client("sqs").change_message_visibility(**receipt, VisibilityTimeout=60)
        except Exception as exc:
            log("heartbeat_error", uid, error=str(exc))


def process(msg, worker, url):
    uid = json.loads(msg["Body"])["task_id"]
    receipt = dict(QueueUrl=url, ReceiptHandle=msg["ReceiptHandle"])
    claim = str(uuid4())
    with connect() as db:
        row = db.execute(
            """UPDATE tasks SET status='running',worker_id=%s,claim=%s,
        retry_count=retry_count+CASE WHEN status='running' THEN 1 ELSE 0 END,
        started_at=now(),heartbeat_at=now() WHERE id=%s AND (status='queued'
        OR (status='running' AND heartbeat_at<now()-interval '50 seconds')) RETURNING *""",
            (worker, claim, uid),
        ).fetchone()
        if not row:
            existing = db.execute(
                "SELECT status FROM tasks WHERE id=%s", (uid,)
            ).fetchone()
            if existing and existing["status"] in ("done", "failed"):
                if url != "postgres":
                    client("sqs").delete_message(**receipt)
            return
    log("started", uid, worker)
    stop = threading.Event()
    thread = threading.Thread(
        target=heartbeat, args=(stop, uid, claim, receipt), daemon=True
    )
    thread.start()
    try:
        start = time.monotonic()
        p = row["params"]
        if row["type"] == "image_resize":
            data = (
                client("s3")
                .get_object(
                    Bucket=setting("bucket/inputs"),
                    Key=p.get("input_key", "sample.jpg"),
                )["Body"]
                .read()
            )
            summary, files = execute(image_resize.run, p, data)
        else:
            summary, files = execute(
                {"csv_aggregate": csv_aggregate.run, "monte_carlo_pi": monte_carlo.run}[
                    row["type"]
                ],
                p,
            )
        time.sleep(max(0, 3 + p.get("extra_ms", 0) / 1000 - (time.monotonic() - start)))
        key = upload(uid, summary, files)
        with connect() as db:
            if not db.execute(
                """UPDATE tasks SET status='done',finished_at=now(),result_key=%s,
            result_summary=%s,error=NULL WHERE id=%s AND claim=%s AND status='running'""",
                (key, Jsonb(summary), uid, claim),
            ).rowcount:
                return
    except Exception as exc:
        log("retry", uid, worker, error=str(exc))
        with connect() as db:
            db.execute(
                """UPDATE tasks SET status='queued',retry_count=retry_count+1,error=%s
            WHERE id=%s AND claim=%s AND status='running'""",
                (str(exc), uid, claim),
            )
        return
    finally:
        stop.set()
        thread.join(timeout=3)
    if url != "postgres":
        client("sqs").delete_message(**receipt)
    log("done", uid, worker)
    completed("standard")


def next_sql_task():
    with connect() as db:
        db.execute("""UPDATE tasks SET status='failed',finished_at=now()
          WHERE retry_count>=3 AND status='queued'""")
        row = db.execute("""UPDATE tasks SET leased_until=now()+interval '60 seconds'
          WHERE id=(SELECT id FROM tasks WHERE
            (lane!='fast' OR created_at<now()-interval '30 seconds') AND (leased_until IS NULL OR leased_until<now()) AND
            (status='queued' OR (status='running' AND heartbeat_at<now()-interval '60 seconds'))
            ORDER BY lane,created_at LIMIT 1 FOR UPDATE SKIP LOCKED)
          RETURNING id""").fetchone()
    if row:
        return {"Body": json.dumps({"task_id": str(row["id"])}), "ReceiptHandle": "sql"}


def report_depth():
    while not shutdown.is_set():
        try:
            with connect() as db:
                counts = db.execute("""SELECT count(*) FILTER(WHERE status='queued') AS visible,
                    count(*) FILTER(WHERE status='running') AS busy,count(*) FILTER(WHERE status='failed' AND alerted_at IS NULL) AS failed FROM tasks""").fetchone()
            client("cloudwatch").put_metric_data(
                Namespace="ComputeFabric",
                MetricData=[
                    dict(
                        MetricName="ApproximateNumberOfMessages" + suffix,
                        Value=counts[key],
                        Dimensions=[
                            dict(Name="QueueName", Value="computefabric-tasks")
                        ],
                    )
                    for suffix, key in [("Visible", "visible"), ("NotVisible", "busy")]
                ]
                + [
                    dict(
                        MetricName="ApproximateNumberOfMessagesVisible",
                        Value=counts["failed"],
                        Dimensions=[dict(Name="QueueName", Value="computefabric-dlq")],
                    )
                ],
            )
        except Exception as exc:
            log("depth_error", error=str(exc))
        shutdown.wait(30)


def main():
    signal.signal(signal.SIGTERM, lambda *_: shutdown.set())
    worker = instance()
    url = setting("queue/task_url")
    if url == "postgres":
        threading.Thread(target=report_depth, daemon=True).start()
    while not shutdown.is_set():
        try:
            if url == "postgres":
                msg = next_sql_task()
                if msg:
                    process(msg, worker, url)
                else:
                    shutdown.wait(2)
                continue
            for msg in (
                client("sqs")
                .receive_message(
                    QueueUrl=url, MaxNumberOfMessages=1, WaitTimeSeconds=20
                )
                .get("Messages", [])
            ):
                process(msg, worker, url)
        except Exception as exc:
            log("worker_error", worker_id=worker, error=str(exc))
            shutdown.wait(3)


if __name__ == "__main__":
    main()
