import hmac
import os

from app.common.config import client, log, setting
from lambdas.database import database


def handler(event, context):
    token = (event.get("queryStringParameters") or {}).get("token", "")
    if not hmac.compare_digest(token.encode(), setting("approval/token").encode()):
        return {"statusCode": 403, "body": "Invalid approval link"}
    name = setting("asg/worker_name")
    asg = client("autoscaling")
    limit = int(os.environ["CEILING"])
    with database() as cur:
        cur.execute("SELECT pg_advisory_xact_lock(202621)")
        old = asg.describe_auto_scaling_groups(AutoScalingGroupNames=[name])[
            "AutoScalingGroups"
        ][0]["MaxSize"]
        if old < limit:
            asg.update_auto_scaling_group(AutoScalingGroupName=name, MaxSize=limit)
        cur.execute(
            "INSERT INTO approvals(action,old_value,new_value,source_ip) VALUES('raise_limit',%s,%s,%s)",
            (old, max(old, limit), event["requestContext"]["http"]["sourceIp"]),
        )
    log("approved", limit=limit)
    return {
        "statusCode": 200,
        "headers": {
            "Content-Type": "text/html",
            "Cache-Control": "no-store",
            "Referrer-Policy": "no-referrer",
        },
        "body": f"<h1>Worker maximum is {max(old, limit)}</h1>",
    }
