output "state_bucket" { value = aws_s3_bucket.storage["state"].id }
output "artifacts_bucket" { value = aws_s3_bucket.storage["artifacts"].id }
output "lock_table" { value = aws_dynamodb_table.locks.name }
output "runner_instance_id" { value = aws_instance.runner.id }
