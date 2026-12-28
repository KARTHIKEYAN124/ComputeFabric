module "serverless" {
  source     = "./modules/serverless"
  role       = data.aws_iam_role.lab.arn
  subnets    = module.network.subnets.app
  sg         = module.security.groups.lambda
  bucket     = var.artifacts_bucket
  release    = var.app_version
  email      = var.alert_email
  fast       = module.queue.fast
  ceiling    = var.worker_max_ceiling
  depends_on = [module.api, module.workers]
}
module "monitoring" {
  source   = "./modules/monitoring"
  alerts   = module.serverless.alerts
  capacity = module.serverless.capacity
  normal   = var.worker_max_normal
  group    = module.workers.name
  alb      = module.api.alb
  target   = module.api.target
  db       = module.data.id
}
