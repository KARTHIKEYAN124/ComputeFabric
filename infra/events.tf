module "serverless" {
  for_each   = module.queue
  source     = "./modules/serverless"
  role       = data.aws_iam_role.lab.arn
  subnets    = module.network.subnets.app
  sg         = module.security.groups.lambda
  bucket     = var.artifacts_bucket
  release    = var.app_version
  email      = var.alert_email
  fast       = each.value.fast
  ceiling    = var.worker_max_ceiling
  depends_on = [module.api, module.workers]
}
module "monitoring" {
  for_each = module.serverless
  source   = "./modules/monitoring"
  alerts   = each.value.alerts
  capacity = each.value.capacity
  normal   = var.worker_max_normal
  group    = module.workers.name
  alb      = module.api.alb
  target   = module.api.target
  db       = module.data.id
}
