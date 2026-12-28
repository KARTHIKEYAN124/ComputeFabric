import json

from app.common.config import completed, execute, log, upload
from app.worker.tasks.monte_carlo import run
from lambdas.database import database


def handler(event, context):
    uid = event.get("task_id") or json.loads(event["Records"][0]["body"])["task_id"]
    try:
        with database() as cur:
            cur.execute(
                "SELECT params FROM tasks WHERE id=%s AND status='queued' AND lane='fast' FOR UPDATE",
                (uid,),
            )
            row = cur.fetchone()
            if not row:
                return
            p = row[0]
            if p.get("samples", 5000000) > 1000000:
                raise ValueError("Exceeded fast lane limit")
            summary, files = execute(run, p)
            key = upload(uid, summary, files)
            cur.execute(
                """UPDATE tasks SET status='done',worker_id='lambda',started_at=now(),finished_at=clock_timestamp(),
            result_key=%s,result_summary=%s,error=NULL WHERE id=%s""",
                (key, json.dumps(summary), uid),
            )
    except Exception as exc:
        with database() as cur:
            cur.execute(
                "UPDATE tasks SET retry_count=retry_count+1,error=%s WHERE id=%s AND status='queued'",
                (str(exc), uid),
            )
        raise
    log("done", uid, "lambda")
    completed("fast")
