import time
from threading import Lock

from fastapi import APIRouter

from app.api.db import connect
from app.common.config import client, setting

router = APIRouter()
lock = Lock()
cache = {}


@router.get("/stats")
def stats():
    with lock:
        if cache.get("until", 0) > time.monotonic():
            return cache["value"]
        data = dict(queued=0, running=0, done=0, failed=0, depth=0, inflight=0)
        with connect() as db:
            for row in db.execute(
                "SELECT status,count(*) AS n FROM tasks GROUP BY status"
            ):
                data[row["status"]] = row["n"]
            data["recent"] = db.execute(
                "SELECT count(*) AS n FROM tasks WHERE status='done' AND finished_at>now()-interval '5 minutes'"
            ).fetchone()["n"]
        sql = setting("queue/task_url") == "postgres"
        if sql:
            data.update(
                depth=data["queued"], inflight=data["running"], dlq=data["failed"]
            )
        for q in [] if sql else ["task", "fast", "dlq"]:
            visible = "ApproximateNumberOfMessages"
            a = client("sqs").get_queue_attributes(
                QueueUrl=setting(f"queue/{q}_url"),
                AttributeNames=[visible, visible + "NotVisible"],
            )["Attributes"]
            if q == "dlq":
                data["dlq"] = int(a[visible])
            else:
                data["depth"] += int(a[visible])
                data["inflight"] += int(a[visible + "NotVisible"])
        group = client("autoscaling").describe_auto_scaling_groups(
            AutoScalingGroupNames=[setting("asg/worker_name")]
        )["AutoScalingGroups"][0]
        data.update(
            desired=group["DesiredCapacity"],
            workers=sum(i["LifecycleState"] == "InService" for i in group["Instances"]),
        )
        cache.update(until=time.monotonic() + 3, value=data)
        return data
