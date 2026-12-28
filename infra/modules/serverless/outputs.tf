output "alerts" { value = aws_sns_topic.main["alerts"].arn }
output "capacity" { value = aws_sns_topic.main["capacity"].arn }
