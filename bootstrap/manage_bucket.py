"""Manage only bootstrap buckets in the current Academy account."""

import re
import sys

import boto3
from botocore.exceptions import ClientError

mode, name = sys.argv[1:]
if not re.fullmatch(r"computefabric-(state|artifacts)-[0-9a-f]{12}", name):
    raise ValueError("Unexpected bucket name")
s3 = boto3.resource("s3", region_name="us-east-1")
bucket = s3.Bucket(name)
owner = boto3.client("sts", region_name="us-east-1").get_caller_identity()["Account"]
try:
    s3.meta.client.head_bucket(Bucket=name, ExpectedBucketOwner=owner)
except ClientError as error:
    if error.response["ResponseMetadata"]["HTTPStatusCode"] != 404:
        raise
    if mode == "destroy":
        sys.exit(0)
    bucket.create()
if mode == "create":
    bucket.Tagging().put(
        Tagging={
            "TagSet": [
                {"Key": "Project", "Value": "ComputeFabric"},
                {"Key": "ManagedBy", "Value": "Terraform"},
            ]
        }
    )
elif mode == "destroy":
    bucket.object_versions.delete()
    bucket.delete()
