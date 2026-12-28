output "buckets" { value = { for k, b in terraform_data.bucket : k => b.output } }
output "host" { value = aws_db_instance.main.address }
output "id" { value = aws_db_instance.main.identifier }
