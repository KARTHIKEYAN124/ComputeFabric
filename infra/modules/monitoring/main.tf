locals {
  alarms = {
    dlq-not-empty       = { ns = var.queue_namespace, metric = "ApproximateNumberOfMessagesVisible", dims = { QueueName = "computefabric-dlq" }, threshold = 0, stat = "Maximum", seconds = 60, periods = 1 }
    alb-5xx             = { ns = "AWS/ApplicationELB", metric = "HTTPCode_Target_5XX_Count", dims = { LoadBalancer = var.alb }, threshold = 10, stat = "Sum", seconds = 300, periods = 1 }
    api-unhealthy-hosts = { ns = "AWS/ApplicationELB", metric = "UnHealthyHostCount", dims = { LoadBalancer = var.alb, TargetGroup = var.target }, threshold = 0, stat = "Maximum", seconds = 60, periods = 2 }
  }
  widgets = [
    { title = "Standard queue", metrics = [[var.queue_namespace, "ApproximateNumberOfMessagesVisible", "QueueName", "computefabric-tasks"], [var.queue_namespace, "ApproximateNumberOfMessagesNotVisible", "QueueName", "computefabric-tasks"]] },
    { title = "Workers", metrics = [["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.group]] },
    { title = "Throughput", metrics = [["ComputeFabric", "TasksCompleted", "Lane", "standard"], ["ComputeFabric", "TasksCompleted", "Lane", "fast"]] },
    { title = "Requests", metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb]] },
    { title = "Target errors", metrics = [["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb]] },
    { title = "Database CPU", metrics = [["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db]] }
  ]
}
resource "aws_cloudwatch_metric_alarm" "alerts" {
  for_each            = local.alarms
  alarm_name          = each.key
  namespace           = each.value.ns
  metric_name         = each.value.metric
  dimensions          = each.value.dims
  threshold           = each.value.threshold
  statistic           = each.value.stat
  period              = each.value.seconds
  evaluation_periods  = each.value.periods
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [var.alerts]
  treat_missing_data  = "notBreaching"
}
resource "aws_cloudwatch_metric_alarm" "capacity" {
  alarm_name          = "workers-at-capacity"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  evaluation_periods  = 3
  alarm_actions       = [var.capacity]
  metric_query {
    id          = "depth"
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
    id          = "workers"
    return_data = false
    metric {
      metric_name = "GroupInServiceInstances"
      namespace   = "AWS/AutoScaling"
      period      = 60
      stat        = "Average"
      dimensions  = { AutoScalingGroupName = var.group }
    }
  }
  metric_query {
    id          = "capacity"
    expression  = "IF((workers >= ${var.normal}) AND (depth > 100),1,0)"
    return_data = true
  }
}
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "ComputeFabric"
  dashboard_body = jsonencode({ widgets = [for i, w in local.widgets : { type = "metric", x = 12 * (i % 2), y = 6 * floor(i / 2), width = 12, height = 6, properties = merge(w, { region = "us-east-1", period = 60, stat = contains([2, 3, 4], i) ? "Sum" : "Average" }) }] })
}
