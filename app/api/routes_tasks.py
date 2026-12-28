import json
from uuid import UUID, uuid4

from fastapi import APIRouter, HTTPException, Query
from psycopg.types.json import Jsonb

from app.api.db import connect
from app.api.models import Batch, Task, lane
from app.common.config import client, log, setting

router = APIRouter()


def enqueue(tasks):
    rows = []
    groups = {"standard": [], "fast": []}
    for task in tasks:
        uid = str(uuid4())
        p = task.params.model_dump(exclude_defaults=True)
        route = lane(task.type, p)
        rows.append((uid, task.type, Jsonb(p), route))
        groups[route].append(dict(Id=uid, MessageBody=json.dumps({"task_id": uid})))
    with connect() as db:
        db.cursor().executemany(
            "INSERT INTO tasks(id,type,params,lane,status) VALUES(%s,%s,%s,%s,'queued')",
            rows,
        )
    if setting("queue/task_url") == "postgres":
        for entry in groups["fast"]:
            try:
                client("lambda").invoke(
                    FunctionName="computefabric-fast_task",
                    InvocationType="Event",
                    Payload=entry["MessageBody"].encode(),
                )
            except Exception:
                log("lambda_fallback", entry["Id"])
        return [r[0] for r in rows]
    pending = {row[0] for row in rows}
    try:
        for route, entries in groups.items():
            if not entries:
                continue
            url = setting(
                "queue/" + ("task" if route == "standard" else "fast") + "_url"
            )
            for i in range(0, len(entries), 10):
                batch = entries[i : i + 10]
                response = client("sqs").send_message_batch(QueueUrl=url, Entries=batch)
                pending.difference_update(item["Id"] for item in response["Successful"])
        if pending:
            raise RuntimeError("Partial SQS failure")
    except Exception as exc:
        log("submission_error", remaining=len(pending))
        with connect() as db:
            db.execute(
                "UPDATE tasks SET status='failed',finished_at=now(),error='Queue submission failed' WHERE status='queued' AND id=ANY(%s::uuid[])",
                (list(pending),),
            )
        raise HTTPException(
            503,
            detail={
                "failed": list(pending),
                "accepted": [r[0] for r in rows if r[0] not in pending],
            },
        ) from exc
    return [r[0] for r in rows]


@router.post("/tasks", status_code=202)
def submit(body: Task):
    return {"task_id": enqueue([body])[0]}


@router.post("/tasks/batch", status_code=202)
def burst(body: Batch):
    kinds = ["image_resize", "csv_aggregate", "monte_carlo_pi"]
    return enqueue(
        Task(type=body.type or kinds[i % 3], params=body.params)
        for i in range(body.count)
    )


@router.get("/tasks/{id}")
def detail(id: UUID):
    with connect() as db:
        row = db.execute("SELECT * FROM tasks WHERE id=%s", (id,)).fetchone()
    if not row:
        raise HTTPException(404, "Unknown task")
    if row["status"] == "done":
        row["result_url"] = client("s3").generate_presigned_url(
            "get_object",
            Params=dict(Bucket=setting("bucket/results"), Key=row["result_key"]),
            ExpiresIn=600,
        )
    return row


@router.get("/tasks")
def latest(status: str | None = None, limit: int = Query(50, ge=1, le=200)):
    with connect() as db:
        return db.execute(
            "SELECT * FROM tasks WHERE (%s::text IS NULL OR status=%s) ORDER BY created_at DESC LIMIT %s",
            (status, status, limit),
        ).fetchall()
