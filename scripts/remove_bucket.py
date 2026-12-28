import sys
import boto3

bucket = boto3.resource('s3', region_name='us-east-1').Bucket(sys.argv[1])
bucket.object_versions.delete()
bucket.delete()
