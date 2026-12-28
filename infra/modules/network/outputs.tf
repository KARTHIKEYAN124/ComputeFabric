output "vpc" { value = aws_vpc.main.id }
output "subnets" { value = { for tier, offset in local.tiers : tier => [for i in range(2) : aws_subnet.main["${tier}${i}"].id] } }
