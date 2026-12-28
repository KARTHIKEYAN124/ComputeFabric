variable "artifacts_bucket" { type = string }
variable "academy_sql_queue" {
  type    = bool
  default = true
}
variable "alert_email" { type = string }
variable "app_version" {
  type    = string
  default = "latest"
}
variable "rds_multi_az" {
  type    = bool
  default = false
}
variable "worker_max_normal" {
  type    = number
  default = 4
}
variable "worker_max_ceiling" {
  type    = number
  default = 10
}
