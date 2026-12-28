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
resource "random_id" "suffix" { byte_length = 6 }
resource "aws_s3_bucket" "storage" {
  for_each      = toset(["state", "artifacts"])
  bucket        = "computefabric-${each.key}-${random_id.suffix.hex}"
  force_destroy = true
}
resource "aws_s3_bucket_public_access_block" "private" {
  for_each                = aws_s3_bucket.storage
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.storage["state"].id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "storage" {
  for_each = aws_s3_bucket.storage
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_dynamodb_table" "locks" {
  name         = "computefabric-locks"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"
  attribute {
    name = "LockID"
    type = "S"
  }
}
data "aws_vpc" "default" { default = true }
data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}
resource "aws_security_group" "runner" {
  vpc_id      = data.aws_vpc.default.id
  description = "Outbound CI connections only"
  egress {
    protocol    = "-1"
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"]
  }
}
resource "aws_instance" "runner" {
  ami                         = nonsensitive(data.aws_ssm_parameter.ami.value)
  instance_type               = "t3.small"
  iam_instance_profile        = data.aws_iam_instance_profile.lab.name
  subnet_id                   = sort(data.aws_subnets.public.ids)[0]
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.runner.id]
  metadata_options { http_tokens = "required" }
  root_block_device {
    encrypted   = true
    volume_size = 20
  }
  user_data_replace_on_change = true
  user_data                   = templatefile("${path.module}/runner-user-data.sh.tpl", { repo = var.github_repo_url, token = var.github_runner_token })
  tags                        = { Name = "computefabric-runner" }
}
