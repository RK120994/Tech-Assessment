terraform {
  backend "s3" {
    bucket         = "rk-terraform-state-bucket"
    key            = "secure-platform/terraform.tfstate"
    region         = "af-south-1"
    encrypt        = true
  }
}