module "network" {
  source = "./modules/network"
  cidr   = "10.20.0.0/16"
}
module "security" {
  source = "./modules/security"
  vpc    = module.network.vpc
  settings = {
    "db/host"         = module.data.host
    "db/name"         = "fabric"
    "db/user"         = "fabricadmin"
    "queue/task_url"  = module.queue.urls.tasks
    "queue/fast_url"  = module.queue.urls.fast
    "queue/dlq_url"   = module.queue.urls.dlq
    "bucket/results"  = module.data.buckets.results
    "bucket/inputs"   = module.data.buckets.inputs
    "asg/worker_name" = "computefabric-worker"
  }
}
