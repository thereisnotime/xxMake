terraform {
  required_version = ">= 1.5"
}

variable "network" {
  type = string
}

resource "terraform_data" "app" {
  input = "app-on-${var.network}"
}

output "name" {
  value = terraform_data.app.output
}
