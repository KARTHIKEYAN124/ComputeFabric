module "data" {
  source    = "./modules/data"
  artifacts = var.artifacts_bucket
  subnets   = module.network.subnets.data
  sg        = module.security.groups.rds
  key       = module.security.key
  password  = module.security.password
  multi     = var.rds_multi_az
}
module "queue" {
  for_each = var.academy_sql_queue ? toset([]) : toset(["sqs"])
  source   = "./modules/queue"
  prefix   = "computefabric"
}
module "edge" {
  source = "./modules/edge"
  origin = module.api.origin
}
module "api" {
  source     = "./modules/api"
  subnets    = module.network.subnets.app
  sg         = module.security.groups.api
  ami        = nonsensitive(data.aws_ssm_parameter.ami.value)
  profile    = data.aws_iam_instance_profile.lab.name
  artifacts  = var.artifacts_bucket
  version_id = var.app_version
  depends_on = [module.network, module.security]
  public     = module.network.subnets.public
  alb_sg     = module.security.groups.alb
  vpc        = module.network.vpc
}
module "workers" {
  queue_namespace = var.academy_sql_queue ? "ComputeFabric" : "AWS/SQS"
  source          = "./modules/workers"
  subnets         = module.network.subnets.app
  sg              = module.security.groups.worker
  ami             = nonsensitive(data.aws_ssm_parameter.ami.value)
  profile         = data.aws_iam_instance_profile.lab.name
  artifacts       = var.artifacts_bucket
  version_id      = var.app_version
  depends_on      = [module.network, module.security]
  maximum         = var.worker_max_normal
}
