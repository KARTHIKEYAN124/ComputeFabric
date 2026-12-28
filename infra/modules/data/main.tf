resource "aws_db_subnet_group" "main" { subnet_ids = var.subnets }
resource "aws_db_instance" "main" {
  identifier                 = "computefabric"
  engine                     = "postgres"
  auto_minor_version_upgrade = true
  engine_version             = "16"
  instance_class             = "db.t3.micro"
  allocated_storage          = 20
  storage_type               = "gp3"
  storage_encrypted          = true
  kms_key_id                 = var.key
  db_name                    = "fabric"
  username                   = "fabricadmin"
  password                   = var.password
  db_subnet_group_name       = aws_db_subnet_group.main.name
  vpc_security_group_ids     = [var.sg]
  multi_az                   = var.multi
  publicly_accessible        = false
  backup_retention_period    = 7
  backup_window              = "02:00-03:00"
  maintenance_window         = "sun:03:30-sun:04:30"
  skip_final_snapshot        = true
  deletion_protection        = false
}
resource "terraform_data" "bucket" {
  for_each         = toset(["inputs", "results"])
  input            = "computefabric-${each.key}-${substr(md5(var.artifacts), 0, 12)}"
  triggers_replace = var.artifacts
  provisioner "local-exec" {
    command = "aws s3api create-bucket --region us-east-1 --bucket ${self.input}"
  }
  provisioner "local-exec" {
    when    = destroy
    command = "python3.11 ../scripts/remove_bucket.py ${self.input}"
  }
}
resource "aws_s3_bucket_public_access_block" "private" {
  for_each                = terraform_data.bucket
  bucket                  = each.value.output
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_server_side_encryption_configuration" "main" {
  for_each = terraform_data.bucket
  bucket   = each.value.output
  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.key
    }
  }
}
resource "aws_s3_bucket_versioning" "main" {
  for_each = terraform_data.bucket
  bucket   = each.value.output
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_lifecycle_configuration" "archive" {
  bucket = aws_s3_bucket_versioning.main["results"].bucket
  rule {
    id     = "archive"
    status = "Enabled"
    filter { prefix = "results/" }
    transition {
      days          = 30
      storage_class = "GLACIER"
    }
    noncurrent_version_expiration { noncurrent_days = 30 }
  }
}
resource "aws_s3_object" "sample" {
  for_each               = fileset("${path.root}/../loadtest/sample_data", "*.jpg")
  bucket                 = terraform_data.bucket["inputs"].output
  key                    = each.key
  source                 = "${path.root}/../loadtest/sample_data/${each.key}"
  source_hash            = filemd5("${path.root}/../loadtest/sample_data/${each.key}")
  kms_key_id             = var.key
  server_side_encryption = "aws:kms"
}
