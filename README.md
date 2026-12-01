# xxMake

[![CI](https://github.com/thereisnotime/xxMake/actions/workflows/ci.yml/badge.svg)](https://github.com/thereisnotime/xxMake/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/thereisnotime/xxMake)](LICENSE)
[![Version](https://img.shields.io/badge/version-2.0.0-blue)](CHANGELOG.md)
[![Terraform | OpenTofu](https://img.shields.io/badge/works%20with-Terraform%20%7C%20OpenTofu-7B42BC)](terraform/)
[![Podman | Docker](https://img.shields.io/badge/containers-Podman%20%7C%20Docker-892CA0)](docker/)

Opinionated, self-contained Makefiles for Terraform/OpenTofu layers and container image projects. Copy one file into a project, run `make`, and you get a documented set of targets for the boring parts: init/plan/apply with a reviewed plan file, state surgery, SOPS secrets, linters and scanners in containers, image builds, tests and pushes.

Prefer [just](https://github.com/casey/just)? [xxJust](https://github.com/thereisnotime/xxJust) ships the same targets, variables and behaviour as justfiles. The two repos are kept in parity.

## Quick start

```bash
# Terraform / OpenTofu layer
curl -fsSL https://raw.githubusercontent.com/thereisnotime/xxMake/master/terraform/Makefile -o Makefile
make            # list targets
make plan       # init, fmt, plan into ./tfplan
make apply      # apply exactly that plan

# Container image project
curl -fsSL https://raw.githubusercontent.com/thereisnotime/xxMake/master/docker/Makefile -o Makefile
make all        # hadolint, build, container-structure-test, trivy
```

```mermaid
flowchart LR
    repo["xxMake"]
    repo --> tf["terraform/Makefile<br/>Terraform | OpenTofu"]
    repo --> dk["docker/Makefile<br/>Podman | Docker"]

    tf --> tcore["Core"]
    tf --> tpa["Plan & Apply"]
    tf --> tstate["State"]
    tf --> tsecrets["Secrets (SOPS)"]
    tf --> tws["Workspaces"]
    tf --> tinspect["Inspect"]
    tf --> tqs["Quality & Security"]
    tf --> tdocs["Docs & Visuals"]
    tf --> tmaint["Maintenance"]

    dk --> dbuild["Build"]
    dk --> drun["Run"]
    dk --> dreg["Registry"]
    dk --> dqs["Quality & Security"]
    dk --> dcompose["Compose"]
    dk --> dmaint["Maintenance"]

    classDef root fill:#1F2937,stroke:#111827,color:#fff
    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef planapply fill:#059669,stroke:#064E3B,color:#fff
    classDef state fill:#D97706,stroke:#78350F,color:#fff
    classDef secrets fill:#CA8A04,stroke:#713F12,color:#fff
    classDef ws fill:#0891B2,stroke:#164E63,color:#fff
    classDef inspect fill:#7C3AED,stroke:#4C1D95,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef docs fill:#DB2777,stroke:#831843,color:#fff
    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    classDef build fill:#4F46E5,stroke:#312E81,color:#fff
    classDef run fill:#059669,stroke:#064E3B,color:#fff
    classDef registry fill:#0891B2,stroke:#164E63,color:#fff
    classDef compose fill:#7C3AED,stroke:#4C1D95,color:#fff
    class repo,tf,dk root
    class tcore core
    class tpa planapply
    class tstate state
    class tsecrets secrets
    class tws ws
    class tinspect inspect
    class tqs,dqs qs
    class tdocs docs
    class tmaint,dmaint maint
    class dbuild build
    class drun run
    class dreg registry
    class dcompose compose
```

## Features

- **Terraform or OpenTofu.** `TF_BIN` picks `terraform` when it is installed and `tofu` otherwise. Every target works with both.
- **Safe plan/apply.** `make plan` writes a plan file, `make apply` applies exactly that file and deletes it. Nothing is auto-approved unless you ask for it with `TF_AUTO_APPROVE=true`.
- **SOPS secrets.** Encrypted tfvars and dotenv files are decrypted into a private temp dir for the duration of the command, with the key configured in `.env`.
- **Podman or Docker.** Every third-party tool (tflint, trivy, checkov, hadolint, dive, terraform-docs, ...) runs in a container with a pinned image tag, so the only thing to install is a container engine.
- **Self-documenting.** `make` lists every target, grouped, from the comments in the file.
- **Self-updating.** `make update-self` pulls the latest release, also when the Makefile is included from a stub.
- **Configurable.** Every setting can come from the environment, an optional `.env` or the command line.

See [terraform/](terraform/) and [docker/](docker/) for the full target lists, variables and diagrams.

## Requirements

- GNU Make 4.x and bash
- curl and git
- podman or docker for the container based targets
- `terraform` (>= 1.5) or `tofu` (>= 1.6) for the terraform Makefile
- optional: sops and age, fzf, graphviz (`dot`), tfk8s

## Goals

1. A Makefile is one self-contained file.
2. `make` with no target prints help.
3. Third-party tools run in containers, not on the host.
4. Biased where the bias is a good practice, for example reviewed plans and pinned tool versions.
5. Parity with [xxJust](https://github.com/thereisnotime/xxJust).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Release notes are in [CHANGELOG.md](CHANGELOG.md).
