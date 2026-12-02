terraform {
  required_version = ">= 1.5"
}

variable "value" {
  type = string
}

resource "terraform_data" "echo" {
  input = var.value
}

output "value" {
  value = terraform_data.echo.output
}
