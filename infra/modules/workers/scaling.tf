resource "aws_autoscaling_policy" "step" {
  for_each                  = { out = 60, in = 120 }
  name                      = "computefabric-${each.key}"
  autoscaling_group_name    = aws_autoscaling_group.main.name
  policy_type               = "StepScaling"
  adjustment_type           = "ChangeInCapacity"
  estimated_instance_warmup = each.value
  dynamic "step_adjustment" {
    for_each = each.key == "out" ? [{ low = 0, high = 40, n = 1 }, { low = 40, high = 190, n = 2 }, { low = 190, high = null, n = 3 }] : [{ low = null, high = 0, n = -1 }]
    content {
      metric_interval_lower_bound = step_adjustment.value.low
      metric_interval_upper_bound = step_adjustment.value.high
      scaling_adjustment          = step_adjustment.value.n
    }
  }
}
resource "aws_cloudwatch_metric_alarm" "out" {
  alarm_name          = "cf-backlog"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 10
  evaluation_periods  = 1
  namespace           = var.queue_namespace
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = "computefabric-tasks" }
  statistic           = "Average"
  period              = 60
  alarm_actions       = [aws_autoscaling_policy.step["out"].arn]
}
resource "aws_cloudwatch_metric_alarm" "idle" {
  alarm_name          = "cf-idle"
  comparison_operator = "LessThanOrEqualToThreshold"
  threshold           = 0
  evaluation_periods  = 3
  alarm_actions       = [aws_autoscaling_policy.step["in"].arn]
  metric_query {
    id          = "m1"
    return_data = false
    metric {
      metric_name = "ApproximateNumberOfMessagesVisible"
      namespace   = var.queue_namespace
      period      = 60
      stat        = "Average"
      dimensions  = { QueueName = "computefabric-tasks" }
    }
  }
  metric_query {
    id          = "m2"
    return_data = false
    metric {
      metric_name = "ApproximateNumberOfMessagesNotVisible"
      namespace   = var.queue_namespace
      period      = 60
      stat        = "Average"
      dimensions  = { QueueName = "computefabric-tasks" }
    }
  }
  metric_query {
    id          = "idle"
    expression  = "m1+m2"
    return_data = true
  }
}
