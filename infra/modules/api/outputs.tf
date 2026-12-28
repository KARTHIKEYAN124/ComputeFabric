output "name" { value = aws_autoscaling_group.main.name }
output "origin" { value = aws_lb.main.dns_name }
output "alb" { value = aws_lb.main.arn_suffix }
output "target" { value = aws_lb_target_group.main.arn_suffix }
