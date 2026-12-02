# Fixture for the xxMake unlock test. The http backend is configured from
# TF_HTTP_ADDRESS / TF_HTTP_LOCK_ADDRESS / TF_HTTP_UNLOCK_ADDRESS, which
# tests/lock-terraform.sh points at state_server.py.
terraform {
  required_version = ">= 1.5"

  backend "http" {}
}

resource "terraform_data" "lock" {
  input = "xxmake"
}
