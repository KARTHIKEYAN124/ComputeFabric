import json
import os
from functools import lru_cache

import boto3
from botocore.config import Config


@lru_cache
def client(service):
    return boto3.client(
        service,
        region_name=os.getenv("AWS_REGION", "us-east-1"),
        config=Config(signature_version="s3v4") if service == "s3" else None,
    )


@lru_cache
def setting(name):
    return client("ssm").get_parameter(
        Name="/computefabric/" + name, WithDecryption=True
    )["Parameter"]["Value"]


def log(event, task_id=None, worker_id=None, **details):
    print(
        json.dumps(dict(event=event, task_id=task_id, worker_id=worker_id, **details)),
        flush=True,
    )


def execute(fn, p, *args):
    if p.get("fail"):
        raise ValueError("Poison task")
    return fn(p, *args)


def upload(task_id, summary, files):
    key = f"results/{task_id}/"
    files["summary.json"] = json.dumps(summary).encode()
    for name, data in files.items():
        client("s3").put_object(
            Bucket=setting("bucket/results"),
            Key=key + name,
            Body=data,
            ContentType={
                "jpg": "image/jpeg",
                "csv": "text/csv",
                "json": "application/json",
            }[name.split(".")[-1]],
        )
    return key + next(iter(files))


def completed(lane):
    client("cloudwatch").put_metric_data(
        Namespace="ComputeFabric",
        MetricData=[
            dict(
                MetricName="TasksCompleted",
                Value=1,
                Dimensions=[dict(Name="Lane", Value=lane)],
            )
        ],
    )
