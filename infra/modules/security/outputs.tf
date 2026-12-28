output "groups" { value = { for k, g in aws_security_group.group : k => g.id } }
output "key" { value = aws_kms_key.main.arn }
output "password" {
  value     = random_password.secret["db/password"].result
  sensitive = true
}

