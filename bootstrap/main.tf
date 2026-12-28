terraform {
  required_version = ">= 1.10, < 2.0"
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
# Existing Academy buckets remain intact when moving off the Object Lock reader.
removed {
  from = aws_s3_bucket.storage
  lifecycle {
    destroy = false
  }
}
resource "terraform_data" "storage" {
  for_each = toset(["state", "artifacts"])
  input    = "computefabric-${each.key}-${random_id.suffix.hex}"
  provisioner "local-exec" {
    command = "python manage_bucket.py create ${self.input}"
  }
  provisioner "local-exec" {
    when    = destroy
    command = "python manage_bucket.py destroy ${self.input}"
  }
}
resource "aws_s3_bucket_public_access_block" "private" {
  for_each                = terraform_data.storage
  bucket                  = each.value.output
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = terraform_data.storage["state"].output
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "storage" {
  for_each = terraform_data.storage
  bucket   = each.value.output
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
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
