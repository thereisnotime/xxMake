terraform {
  required_version = ">= 1.5"
}

resource "terraform_data" "network" {
  input = "xxmake-network"
}

output "name" {
  value = terraform_data.network.output
}
