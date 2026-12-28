mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-abcdef01234567890" }
  }
  mock_data "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/LabRole" }
  }
}
mock_provider "random" {}
variables {
  alert_email      = "local@example.invalid"
  artifacts_bucket = "computefabric-test"
}
run "plan" {
  command = plan
  assert {
    condition     = length(module.network.subnets.app) == 2 && length(module.network.subnets.data) == 2
    error_message = "Two private zones required."
  }
}
