terraform {
  required_version = ">= 1.6, < 2.0"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
}
provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Project = "ComputeFabric", ManagedBy = "Terraform" }
  }
}
data "aws_iam_instance_profile" "lab" { name = "LabInstanceProfile" }
data "aws_ssm_parameter" "ami" { name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64" }
data "aws_iam_role" "lab" { name = "LabRole" }
