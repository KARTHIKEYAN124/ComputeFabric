output "public_url" { value = module.edge.url }
output "dashboard" { value = "https://us-east-1.console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=ComputeFabric" }
output "api_group" { value = module.api.name }
output "worker_group" { value = module.workers.name }
output "academy_sql_queue" { value = var.academy_sql_queue }
