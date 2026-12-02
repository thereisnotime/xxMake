# Unit 2 of the xxMake terragrunt fixture. It reads the output of ../network,
# so run-all has to order the two units.
dependency "network" {
  config_path = "../network"

  mock_outputs = {
    name = "mocked-network"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan", "fmt"]
}

inputs = {
  network = dependency.network.outputs.name
}
