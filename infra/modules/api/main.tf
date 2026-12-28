resource "aws_launch_template" "main" {
  name_prefix            = "cf-api-"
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
  user_data = base64encode(templatefile("${path.root}/../app/deploy/user-data-api.sh.tpl", { bucket = var.artifacts, version = var.version_id }))
}
resource "aws_autoscaling_group" "main" {
  name                      = "computefabric-api"
  min_size                  = 2
  desired_capacity          = 2
  max_size                  = 4
  vpc_zone_identifier       = var.subnets
  health_check_type         = "ELB"
  health_check_grace_period = 120
  enabled_metrics           = ["GroupInServiceInstances", "GroupDesiredCapacity"]
  launch_template {
    id      = aws_launch_template.main.id
    version = tostring(aws_launch_template.main.latest_version)
  }
  dynamic "tag" {
    for_each = { Name = "computefabric-api", Project = "ComputeFabric", ManagedBy = "Terraform" }
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
  lifecycle { ignore_changes = [desired_capacity] }
  target_group_arns = [aws_lb_target_group.main.arn]
  depends_on        = [aws_lb_listener.main]
}
resource "aws_lb" "main" {
  name                       = "computefabric"
  subnets                    = var.public
  security_groups            = [var.alb_sg]
  drop_invalid_header_fields = true
}
resource "aws_lb_target_group" "main" {
  vpc_id               = var.vpc
  port                 = 80
  protocol             = "HTTP"
  deregistration_delay = 30
  health_check {
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 15
  }
}
resource "aws_lb_listener" "main" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }
}
resource "aws_autoscaling_policy" "tracking" {
  for_each               = { ALBRequestCountPerTarget = 200, ASGAverageCPUUtilization = 60 }
  name                   = each.key
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    target_value = each.value
    predefined_metric_specification {
      predefined_metric_type = each.key
      resource_label         = each.key == "ALBRequestCountPerTarget" ? "${aws_lb.main.arn_suffix}/${aws_lb_target_group.main.arn_suffix}" : null
    }
  }
}
