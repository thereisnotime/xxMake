# Provider-free fixture for the xxMake smoke tests. terraform_data is built in,
# so init needs no network and works the same with Terraform and OpenTofu.
terraform {
  required_version = ">= 1.5"
}

variable "name" {
  type    = string
  default = "xxmake"
}

# Set by the SOPS smoke test from an encrypted secrets.sops.tfvars.
variable "secret" {
  type      = string
  default   = "not-set"
  sensitive = true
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

output "secret" {
  value     = var.secret
  sensitive = true
}

# Uses the secret, so plan-md has a resource whose value must never show up.
resource "terraform_data" "secret" {
  input = var.secret
}
