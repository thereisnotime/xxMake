# Provider-free fixture for the xxMake smoke tests. terraform_data is built in,
# so init needs no network and works the same with Terraform and OpenTofu.
terraform {
  required_version = ">= 1.5"
}

variable "name" {
  type    = string
  default = "xxmake"
}

resource "terraform_data" "smoke" {
  input = var.name
}

module "echo" {
  source = "./modules/echo"
  value  = terraform_data.smoke.output
}

output "smoke" {
  value = terraform_data.smoke.output
}

output "echo" {
  value = module.echo.value
}
