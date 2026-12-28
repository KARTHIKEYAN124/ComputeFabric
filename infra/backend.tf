terraform {
  backend "s3" {
    key     = "computefabric/main.tfstate"
    region  = "us-east-1"
    encrypt = true
  }
}
