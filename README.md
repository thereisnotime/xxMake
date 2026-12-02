# xxMake

[![CI](https://github.com/thereisnotime/xxMake/actions/workflows/ci.yml/badge.svg)](https://github.com/thereisnotime/xxMake/actions/workflows/ci.yml)
[![Helm](https://github.com/thereisnotime/xxMake/actions/workflows/helm.yml/badge.svg)](https://github.com/thereisnotime/xxMake/actions/workflows/helm.yml)
[![Release](https://img.shields.io/github/v/release/thereisnotime/xxMake)](https://github.com/thereisnotime/xxMake/releases/latest)
[![License: MIT](https://img.shields.io/github/license/thereisnotime/xxMake)](LICENSE)
[![Renovate](https://img.shields.io/badge/renovate-enabled-1A1F6C?logo=renovatebot)](renovate.json)
[![Terraform | OpenTofu | Terragrunt](https://img.shields.io/badge/works%20with-Terraform%20%7C%20OpenTofu%20%7C%20Terragrunt-7B42BC)](terraform/)
[![Podman | Docker](https://img.shields.io/badge/containers-Podman%20%7C%20Docker-892CA0)](docker/)
[![Helm 3 | 4](https://img.shields.io/badge/helm-3%20%7C%204-0F766E)](helm/)

Opinionated, self-contained Makefiles for Terraform/OpenTofu layers, container image projects and Helm charts. Copy one file into a project, run `make`, and you get a documented set of targets for the boring parts: init/plan/apply with a reviewed plan file, state surgery, SOPS secrets, linters and scanners in containers, image builds, tests and pushes, chart releases that never touch the wrong cluster.

Prefer [just](https://github.com/casey/just)? [xxJust](https://github.com/thereisnotime/xxJust) ships the same targets, variables and behaviour as justfiles. The two repos are kept in parity, and CI checks it.

## Quick start

Every release ships the files as `terraform.Makefile`, `docker.Makefile` and `helm.Makefile`, with a `SHA256SUMS`:

```bash
base=https://github.com/thereisnotime/xxMake/releases/latest/download
curl -fsSLO "$base/terraform.Makefile"
curl -fsSL "$base/SHA256SUMS" | sha256sum -c --ignore-missing
mv terraform.Makefile Makefile

make            # list targets
make plan       # init, fmt, plan into ./tfplan
make apply      # apply exactly that plan
```

Same for a container image project (`docker.Makefile`: `make all` runs hadolint, build, container-structure-test and trivy) and a chart (`helm.Makefile`: `make lint template kubeconform`, then `make install KUBE_CONTEXT=...`).

```mermaid
flowchart LR
    repo["xxMake"]
    repo --> tf["terraform/Makefile<br/>Terraform | OpenTofu | Terragrunt"]
    repo --> dk["docker/Makefile<br/>Podman | Docker"]
    repo --> hm["helm/Makefile<br/>Helm 3 | 4"]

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

    hm --> hcore["Core"]
    hm --> hrel["Release"]
    hm --> hsecrets["Secrets (SOPS)"]
    hm --> hqs["Quality & Security"]
    hm --> hpkg["Package"]
    hm --> hdocs["Docs"]
    hm --> hmaint["Maintenance"]

    classDef root fill:#1F2937,stroke:#111827,color:#fff
    classDef helm fill:#0F766E,stroke:#134E4A,color:#fff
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
    class hm helm
    class tcore,hcore core
    class tpa,hrel planapply
    class tstate state
    class tsecrets,hsecrets secrets
    class tws ws
    class tinspect inspect
    class tqs,dqs,hqs qs
    class tdocs,hdocs docs
    class tmaint,dmaint,hmaint maint
    class dbuild build
    class drun run
    class dreg,hpkg registry
    class dcompose compose
```

## Features

- **Terraform, OpenTofu or Terragrunt.** `TF_BIN` picks `terraform` when it is installed and `tofu` otherwise. `TF_BIN=terragrunt` drives a unit, and `make run-all plan` a whole stack.
- **Safe plan/apply.** `make plan` writes a plan file, `make apply` applies exactly that file and deletes it. Nothing is auto-approved unless you ask for it with `TF_AUTO_APPROVE=true`. `make plan-md` turns the plan into Markdown for a pull request, without the secrets.
- **Helm without surprises.** Every cluster target needs an explicit `KUBE_CONTEXT`, never the current one, shows a diff before installing and asks first.
- **SOPS secrets.** Encrypted tfvars, dotenv and Helm values files are decrypted into a private temp dir for the duration of the command, with the key configured in `.env`.
- **Podman or Docker.** Every third-party tool (tflint, trivy, checkov, hadolint, kubeconform, dive, terraform-docs, helm-docs, ...) runs in a container with a pinned image tag, so the only thing to install is a container engine. Renovate keeps the pins current.
- **Pre-commit.** `make pre-commit` is a fast local gate in every file, `make hook-install` wires it into git, and the repo works as a [pre-commit](https://pre-commit.com) hook source.
- **Self-documenting.** `make` lists every target, grouped, from the comments in the file.
- **Verified updates.** `make update-self` pulls the latest release and checks it against the release's `SHA256SUMS` before replacing anything, also when the Makefile is included from a stub.
- **Configurable.** Every setting can come from the environment, an optional `.env` or the command line.

See [terraform/](terraform/), [docker/](docker/) and [helm/](helm/) for the full target lists, variables and diagrams.

## Releases and updates

A `v*` tag builds the release: the workflow checks that every `MAKE_VERSION` matches the tag, uploads the three Makefiles with a `SHA256SUMS`, and takes the notes from [CHANGELOG.md](CHANGELOG.md). `make update-self` reads from there.

```mermaid
sequenceDiagram
    actor Dev as maintainer
    participant GH as GitHub release
    participant Make as make update-self
    participant File as your Makefile
    Dev->>GH: push tag v2.1.0
    GH->>GH: version lines == tag?
    GH->>GH: publish *.Makefile + SHA256SUMS + CHANGELOG notes
    Make->>GH: download terraform.Makefile + SHA256SUMS
    Make->>Make: sha256sum -c (missing or wrong = stop)
    Make->>Make: newer than mine? (sort -V)
    Make->>File: replace (or the included file in template mode)
```

`UPDATE_CHANNEL=master` still takes the file straight from the master branch, without a checksum, and says so.

## Pre-commit

Each Makefile has a `pre-commit` target: fmt-check, validate, tflint and trivy for terraform, hadolint for docker, helm lint and kubeconform for helm. `make hook-install` writes a git hook that runs it. With the pre-commit framework:

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/thereisnotime/xxMake
    rev: v2.1.0
    hooks:
      - id: xxmake-terraform
        args: [-C, infra/app]
      - id: xxmake-docker
        args: [-C, images/api]
      - id: xxmake-helm
        args: [-C, charts/web]
```

The hooks are `language: system`: they run `make pre-commit` with the Makefile in your repo, from the folder given with `-C`.

## Requirements

- GNU Make 4.x and bash
- curl and git
- podman or docker for the container based targets
- `terraform` (>= 1.5) or `tofu` (>= 1.6) for the terraform Makefile; optional: terragrunt (>= 0.80)
- `helm` 3 or 4 for the helm Makefile
- optional: sops and age, jq, fzf, graphviz (`dot`), tfk8s

## Goals

1. A Makefile is one self-contained file.
2. `make` with no target prints help.
3. Third-party tools run in containers, not on the host.
4. Biased where the bias is a good practice, for example reviewed plans, explicit cluster contexts and pinned tool versions.
5. Parity with [xxJust](https://github.com/thereisnotime/xxJust).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Release notes are in [CHANGELOG.md](CHANGELOG.md).
