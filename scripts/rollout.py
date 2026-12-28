"""Roll out the application on existing Academy hosts, one at a time."""

import re
import sys
import time
import boto3

release, bucket = sys.argv[1:]
assert re.fullmatch("[a-f0-9]{40,64}", release)
assert re.fullmatch("[a-z0-9.-]+", bucket)
asg = boto3.client("autoscaling")
ssm = boto3.client("ssm")
for role in ["api", "worker"]:
    group = asg.describe_auto_scaling_groups(
        AutoScalingGroupNames=["computefabric-" + role]
    )["AutoScalingGroups"][0]
    for host in group["Instances"]:
        if host["LifecycleState"] != "InService":
            continue
        instance = host["InstanceId"]
        script = f"""set -eu
cd /opt/computefabric
aws s3 cp s3://{bucket}/app/{release}/app.zip app.zip --region us-east-1
unzip -oq app.zip
venv/bin/pip install -q -r app/{role}/requirements.txt
systemctl restart computefabric-{role}
sleep 4
systemctl is-active computefabric-{role}
"""
        if role == "api":
            script += "curl -fsS --retry 8 --retry-connrefused --retry-delay 3 http://localhost/health"
        command = ssm.send_command(
            InstanceIds=[instance],
            DocumentName="AWS-RunShellScript",
            Parameters={"commands": [script]},
        )["Command"]["CommandId"]
        for _ in range(90):
            time.sleep(3)
            result = ssm.get_command_invocation(CommandId=command, InstanceId=instance)
            if result["Status"] == "Success":
                print(role, instance, "updated")
                break
            if result["Status"] not in ["InProgress", "Pending", "Delayed"]:
                raise RuntimeError(result["StandardErrorContent"][-500:])
        else:
            raise TimeoutError(instance)
