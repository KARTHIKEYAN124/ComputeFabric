data "aws_availability_zones" "available" { state = "available" }
locals {
  tiers   = { public = 0, app = 10, data = 20 }
  subnets = merge([for tier, offset in local.tiers : { for i in range(2) : "${tier}${i}" => { tier = tier, index = i, number = offset + i } }]...)
}
resource "aws_vpc" "main" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
}
resource "aws_subnet" "main" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.main.id
  availability_zone = data.aws_availability_zones.available.names[each.value.index]
  cidr_block        = cidrsubnet(var.cidr, 8, each.value.number)
  tags              = { Name = each.key }
}
resource "aws_internet_gateway" "main" { vpc_id = aws_vpc.main.id }
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.main["public0"].id
  depends_on    = [aws_internet_gateway.main]
}
resource "aws_route_table" "tier" {
  for_each = local.tiers
  vpc_id   = aws_vpc.main.id
}
resource "aws_route" "default" {
  for_each               = aws_route_table.tier
  route_table_id         = each.value.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = each.key == "public" ? aws_internet_gateway.main.id : null
  nat_gateway_id         = each.key != "public" ? aws_nat_gateway.main.id : null
}
resource "aws_route_table_association" "main" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.main[each.key].id
  route_table_id = aws_route_table.tier[each.value.tier].id
}
resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.main.id
  service_name    = "com.amazonaws.us-east-1.s3"
  route_table_ids = [for tier in ["app", "data"] : aws_route_table.tier[tier].id]
}
