variable "subnets" { type = list(string) }
variable "sg" { type = string }
variable "ami" { type = string }
variable "profile" { type = string }
variable "artifacts" { type = string }
variable "version_id" { type = string }
variable "maximum" { type = number }
variable "queue_namespace" { type = string }
