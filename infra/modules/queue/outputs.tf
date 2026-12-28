output "urls" { value = merge({ for k, q in aws_sqs_queue.work : k => q.url }, { dlq = aws_sqs_queue.dlq.url }) }
output "fast" { value = aws_sqs_queue.work["fast"].arn }
