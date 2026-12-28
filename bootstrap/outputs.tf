output "state_bucket" { value = terraform_data.storage["state"].output }
output "artifacts_bucket" { value = terraform_data.storage["artifacts"].output }
output "runner_instance_id" { value = aws_instance.runner.id }
