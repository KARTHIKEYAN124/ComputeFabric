resource "aws_sns_topic" "main" {
  for_each = toset(["alerts", "capacity"])
  name     = "computefabric-${each.key}"
}
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.main["alerts"].arn
  protocol  = "email"
  endpoint  = var.email
}
resource "aws_apigatewayv2_api" "main" {
  name          = "computefabric"
  protocol_type = "HTTP"
}
resource "aws_lambda_function" "main" {
  for_each      = { fast_task = 25, reaper = 50, approve = 20, approval_request = 15 }
  function_name = "computefabric-${each.key}"
  role          = var.role
  runtime       = "python3.11"
  handler       = "handler.handler"
  s3_bucket     = var.bucket
  s3_key        = "lambdas/${var.release}/${each.key}.zip"
  timeout       = each.value
  memory_size   = 512
  dynamic "vpc_config" {
    for_each = each.key == "approval_request" ? [] : [1]
    content {
      subnet_ids         = var.subnets
      security_group_ids = [var.sg]
    }
  }
  environment {
    variables = {
      SQL_QUEUE    = tostring(var.sql)
      ALERTS       = aws_sns_topic.main["alerts"].arn
      CEILING      = tostring(var.ceiling)
      APPROVAL_URL = "${aws_apigatewayv2_api.main.api_endpoint}/approve"
    }
  }
  depends_on = [aws_cloudwatch_log_group.logs]
}
resource "aws_cloudwatch_log_group" "logs" {
  for_each          = toset(["fast_task", "reaper", "approval_request", "approve"])
  name              = "/aws/lambda/computefabric-${each.key}"
  retention_in_days = 7
}
resource "aws_lambda_event_source_mapping" "fast" {
  for_each         = var.sql ? toset([]) : toset(["sqs"])
  event_source_arn = var.fast
  function_name    = aws_lambda_function.main["fast_task"].arn
  batch_size       = 1
  scaling_config { maximum_concurrency = 5 }
}
resource "aws_cloudwatch_event_rule" "minute" {
  name                = "computefabric-reaper"
  schedule_expression = "rate(1 minute)"
}
resource "aws_cloudwatch_event_target" "reaper" {
  rule = aws_cloudwatch_event_rule.minute.name
  arn  = aws_lambda_function.main["reaper"].arn
}
resource "aws_lambda_permission" "invoke" {
  for_each = {
    reaper           = { service = "events", arn = aws_cloudwatch_event_rule.minute.arn }
    approve          = { service = "apigateway", arn = "${aws_apigatewayv2_api.main.execution_arn}/*/GET/approve" }
    approval_request = { service = "sns", arn = aws_sns_topic.main["capacity"].arn }
  }
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.main[each.key].function_name
  principal     = "${each.value.service}.amazonaws.com"
  source_arn    = each.value.arn
}
resource "aws_sns_topic_subscription" "capacity" {
  topic_arn  = aws_sns_topic.main["capacity"].arn
  protocol   = "lambda"
  endpoint   = aws_lambda_function.main["approval_request"].arn
  depends_on = [aws_lambda_permission.invoke]
}
resource "aws_apigatewayv2_integration" "approve" {
  api_id                 = aws_apigatewayv2_api.main.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.main["approve"].invoke_arn
  payload_format_version = "2.0"
}
resource "aws_apigatewayv2_route" "approve" {
  api_id    = aws_apigatewayv2_api.main.id
  route_key = "GET /approve"
  target    = "integrations/${aws_apigatewayv2_integration.approve.id}"
}
resource "aws_apigatewayv2_stage" "live" {
  api_id      = aws_apigatewayv2_api.main.id
  name        = "$default"
  auto_deploy = true
}
