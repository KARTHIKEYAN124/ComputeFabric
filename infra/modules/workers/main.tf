resource "aws_launch_template" "main" {
  name_prefix            = "cf-worker-"
  image_id               = var.ami
  instance_type          = "t3.micro"
  vpc_security_group_ids = [var.sg]
  iam_instance_profile { name = var.profile }
  metadata_options { http_tokens = "required" }
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      encrypted             = true
      delete_on_termination = true
    }
  }
  user_data = base64encode(templatefile("${path.root}/../app/deploy/user-data-worker.sh.tpl", { bucket = var.artifacts, version = var.version_id }))
}
resource "aws_autoscaling_group" "main" {
  name                      = "computefabric-worker"
  min_size                  = 1
  desired_capacity          = 1
  max_size                  = var.maximum
  vpc_zone_identifier       = var.subnets
  health_check_type         = "EC2"
  health_check_grace_period = 120
  enabled_metrics           = ["GroupInServiceInstances", "GroupDesiredCapacity"]
  launch_template {
    id      = aws_launch_template.main.id
    version = tostring(aws_launch_template.main.latest_version)
  }
  dynamic "tag" {
    for_each = { Name = "computefabric-worker", Project = "ComputeFabric", ManagedBy = "Terraform" }
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
  lifecycle { ignore_changes = [desired_capacity, max_size] }

}
