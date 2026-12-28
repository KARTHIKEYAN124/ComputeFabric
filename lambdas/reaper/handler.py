import json
import os

from app.common.config import client, log, setting
from lambdas.database import database


def handler(event, context):
    if os.getenv("SQL_QUEUE") == "true":
        with database() as cur:
            cur.execute("""UPDATE tasks SET status='queued',retry_count=retry_count+1,claim=NULL
                WHERE status='running' AND heartbeat_at<now()-interval '3 minutes'""")
            cur.execute("""UPDATE tasks SET status='failed',finished_at=now()
                WHERE status='queued' AND retry_count>=3""")
            cur.execute("""SELECT id FROM tasks WHERE status='failed' AND alerted_at IS NULL
                ORDER BY finished_at LIMIT 100 FOR UPDATE SKIP LOCKED""")
            ids = [str(r[0]) for r in cur.fetchall()]
            if ids:
                client("sns").publish(
                    TopicArn=os.environ["ALERTS"],
                    Subject="ComputeFabric failed tasks",
                    Message="Delivery attempts exhausted for " + ", ".join(ids),
                )
                for uid in ids:
                    cur.execute("UPDATE tasks SET alerted_at=now() WHERE id=%s", (uid,))
            log("sql_reaper", alerts=len(ids))
        return
    sqs = client("sqs")
    url = setting("queue/dlq_url")
    messages = sqs.receive_message(
        QueueUrl=url, MaxNumberOfMessages=10, VisibilityTimeout=90
    ).get("Messages", [])
    failed = []
    with database() as cur:
        cur.execute("""UPDATE tasks SET status='queued',retry_count=retry_count+1,claim=NULL
        WHERE status='running' AND heartbeat_at<now()-interval '3 minutes'""")
        log("reaped", count=cur.rowcount)
        for msg in messages:
            uid = json.loads(msg["Body"])["task_id"]
            cur.execute(
                """UPDATE tasks SET status='failed',finished_at=coalesce(finished_at,now()),
            error=coalesce(error,'Delivery attempts exhausted') WHERE id=%s AND status!='done'""",
                (uid,),
            )
            if cur.rowcount:
                failed.append(uid)
    if failed:
        client("sns").publish(
            TopicArn=os.environ["ALERTS"],
            Subject="ComputeFabric failed tasks",
            Message="Delivery attempts exhausted for " + ", ".join(failed),
        )
    for msg in messages:
        sqs.delete_message(QueueUrl=url, ReceiptHandle=msg["ReceiptHandle"])
