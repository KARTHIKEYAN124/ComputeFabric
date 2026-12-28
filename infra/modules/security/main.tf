data "aws_ec2_managed_prefix_list" "edge" { name = "com.amazonaws.global.cloudfront.origin-facing" }
resource "aws_security_group" "group" {
  for_each    = toset(["alb", "api", "worker", "lambda", "rds"])
  name_prefix = "cf-${each.key}-"
  description = "ComputeFabric ${each.key}"
  vpc_id      = var.vpc
  egress {
    description = "Outbound access via tier routing"
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
}
resource "aws_vpc_security_group_ingress_rule" "edge" {
  security_group_id = aws_security_group.group["alb"].id
  prefix_list_id    = data.aws_ec2_managed_prefix_list.edge.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "CloudFront origins"
}
resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each                     = { alb = "api", api = "rds", lambda = "rds", worker = "rds" }
  security_group_id            = aws_security_group.group[each.value].id
  referenced_security_group_id = aws_security_group.group[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = each.value == "api" ? 80 : 5432
  to_port                      = each.value == "api" ? 80 : 5432
  description                  = "From ${each.key}"
}
resource "aws_kms_key" "main" {
  enable_key_rotation     = true
  deletion_window_in_days = 7
}
resource "aws_kms_alias" "main" {
  name          = "alias/computefabric"
  target_key_id = aws_kms_key.main.key_id
}
resource "random_password" "secret" {
  for_each = { "db/password" = 24, "approval/token" = 32 }
  length   = each.value
  special  = false
}
resource "aws_ssm_parameter" "secret" {
  for_each = random_password.secret
  name     = "/computefabric/${each.key}"
  type     = "SecureString"
  key_id   = aws_kms_key.main.arn
  value    = each.value.result
}
resource "aws_ssm_parameter" "config" {
  for_each = var.settings
  name     = "/computefabric/${each.key}"
  type     = "String"
  value    = each.value
}
