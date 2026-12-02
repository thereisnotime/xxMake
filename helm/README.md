# helm

A Makefile for Helm charts and releases. It lints and renders charts, validates the output with kubeconform, installs with a diff preview and a confirmation, refuses to touch a cluster unless you name the context, decrypts SOPS values files on the fly, and packages and pushes charts to an OCI registry.

Works with Helm 3 (3.8 or newer; `dry-run` needs 3.13) and Helm 4. Same targets, same variables and same behaviour as the justfile in [xxJust](https://github.com/thereisnotime/xxJust/tree/master/helm).

## Contents

- [Install](#install)
- [Update](#update)
- [Template mode](#template-mode)
- [Cluster safety](#cluster-safety)
- [The release workflow](#the-release-workflow)
- [Targets](#targets)
- [Variables](#variables)
- [Secrets with SOPS](#secrets-with-sops)
- [pre-commit](#pre-commit)
- [Notes](#notes)

## Install

Drop the file next to your `Chart.yaml`, or in the directory you deploy from:

```bash
curl -fsSL https://github.com/thereisnotime/xxMake/releases/latest/download/helm.Makefile -o Makefile
make help
make req      # checks helm, timeout, the container engine and optional tools
```

`CHART` defaults to `.`. Point it at a chart directory (`CHART=charts/app`) or a remote chart (`CHART=oci://ghcr.io/org/charts/app`, `CHART=bitnami/nginx`). The release name comes from `name:` in `Chart.yaml`, or from the last part of `CHART` for remote charts; override it with `RELEASE=`.

Needs GNU Make 4.x, bash, curl, coreutils `timeout` (or `gtimeout` on macOS), helm, and podman or docker for kubeconform, trivy, checkov and helm-docs. The `diff` target and the preview in `install` need the [helm-diff](https://github.com/databus23/helm-diff) plugin.

## Update

```bash
make update-self
```

By default (`UPDATE_CHANNEL=release`) it downloads `helm.Makefile` and `SHA256SUMS` from the latest GitHub release, checks the file against its line in `SHA256SUMS`, compares versions with `sort -V`, and only replaces your copy when the release is newer. A missing `SHA256SUMS`, a missing line or a wrong checksum stops the update and leaves your file alone.

`UPDATE_CHANNEL=master` takes the file straight from the master branch, without a checksum (it warns). Use it to try unreleased changes. `MAKE_RELEASE_URL` and `MAKE_REPOSITORY` point the two channels at a fork, or at a `file://` URL when testing.

```mermaid
sequenceDiagram
    actor You
    participant Make as make update-self
    participant GH as GitHub release (latest)
    participant Tmp as temp dir
    You->>Make: make update-self
    Make->>GH: GET helm.Makefile
    Make->>GH: GET SHA256SUMS
    GH-->>Tmp: both files
    Make->>Tmp: sha256sum -c on the helm.Makefile line
    alt checksum missing or wrong
        Make-->>You: error, nothing changed
    else checksum OK and the release is newer (sort -V)
        Make->>Make: overwrite the Makefile (or the included file)
        Make-->>You: Updated to the new version
    else same or older
        Make-->>You: Already up to date
    end
```

## Template mode

With several charts or environments in one repo, keep one copy of the Makefile and put a stub where you deploy from:

```make
#!make
include ../../lib/helm.mk
```

Every target works from the stub's directory, and `make update-self` updates the included file, not the stub.

## Cluster safety

Every target that talks to a cluster (`diff`, `dry-run`, `install`, `rollback`, `uninstall`, `status`, `history`, `values`, `manifest`, `test`) needs `KUBE_CONTEXT`. There is no default and the current kubectl context is never used: without `KUBE_CONTEXT` the target stops before anything runs. The context goes to helm as `--kube-context`, the namespace as `--namespace`, and each call prints `context=<ctx> namespace=<ns> release=<rel>` first.

```bash
make status KUBE_CONTEXT=kind-dev
make install KUBE_CONTEXT=prod-eu NAMESPACE=shop
```

Put `KUBE_CONTEXT` in a per-environment `.env` if you don't want to type it. `KUBECONFIG` is honoured as usual.

Cluster calls run under `timeout HELM_CMD_TIMEOUT` (300s), so an unreachable API server can't hang make forever. Commands that wait for resources (`install`, `rollback`, `uninstall`, `test`) get `HELM_CMD_TIMEOUT` on top of `HELM_TIMEOUT`, so helm's own `--timeout`, and with it the automatic rollback of a failed install, always fires first. When the outer timeout fires (exit code 124) you get an error saying so, instead of a silent stop.

## The release workflow

```mermaid
flowchart LR
    lint([make lint]) --> kc([make kubeconform]) --> dry(["make dry-run<br/>--dry-run=server"])
    dry --> install([make install])
    install --> diff{"helm-diff<br/>preview"}
    diff --> ask{"you confirm<br/>(CONFIRM=yes skips)"}
    ask -- yes --> up["upgrade --install<br/>--create-namespace --wait<br/>--atomic / --rollback-on-failure"]
    ask -- no --> stop["nothing changes"]
    up --> test([make test])
    up -. something wrong .-> rb(["make rollback [REV]"])
    up -. done with it .-> un([make uninstall])

    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef release fill:#059669,stroke:#064E3B,color:#fff
    classDef neutral fill:#475569,stroke:#1E293B,color:#fff
    class lint core
    class kc qs
    class dry,install,test,rb,un release
    class diff,ask,up,stop neutral
```

`install` is `helm upgrade --install`, so the same target installs and upgrades. It is atomic: `--atomic` on Helm 3, `--rollback-on-failure` on Helm 4 (picked automatically), plus `--wait` and `--create-namespace`. With helm-diff installed you see what changes before the question; without it you get a warning and the question.

## Targets

```mermaid
flowchart LR
    mk["helm/Makefile"]
    mk --> core["Core<br/>deps · deps-update · lint<br/>template · version · req"]
    mk --> rel["Release<br/>diff · dry-run · install · rollback · uninstall<br/>status · history · values · manifest · test"]
    mk --> secrets["Secrets (SOPS)<br/>sops-files · sops-check · sops-edit<br/>sops-encrypt · sops-decrypt"]
    mk --> qs["Quality & Security<br/>kubeconform · trivy · checkov · scan"]
    mk --> pkg["Package<br/>package · push · registry-login"]
    mk --> docs["Docs<br/>docs"]
    mk --> maint["Maintenance<br/>pre-commit · hook-install · clean<br/>update-self · help"]

    classDef root fill:#0F766E,stroke:#134E4A,color:#fff
    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef release fill:#059669,stroke:#064E3B,color:#fff
    classDef secrets fill:#CA8A04,stroke:#713F12,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef pkg fill:#0891B2,stroke:#164E63,color:#fff
    classDef docs fill:#DB2777,stroke:#831843,color:#fff
    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    class mk root
    class core core
    class rel release
    class secrets secrets
    class qs qs
    class pkg pkg
    class docs docs
    class maint maint
```

Targets that take arguments read them as extra words: `make rollback 3`. `ARGS="..."` works too. A missing argument fails before anything runs.

Targets marked with ⚠ ask for confirmation. `CONFIRM=yes` skips the question. Targets marked with ☸ need `KUBE_CONTEXT`.

### 🧱 Core

| Target | What it does | Example |
| --- | --- | --- |
| `deps` | `dependency build` from `Chart.lock`; `dependency update` when there is no lock yet | `make deps` |
| `deps-update` | `dependency update` (refreshes `Chart.lock`) | `make deps-update` |
| `lint` | `lint --strict` with the values files (SOPS ones decrypted) | `make lint` |
| `template` | Renders to stdout, or into a directory with `OUT=` | `make template OUT=rendered` |
| `version` | xxMake, helm and engine versions | `make version` |
| `req` | Checks helm (>= 3.8), `timeout`/`gtimeout`, the engine, helm-diff and optional tools | `make req` |

### 🚀 Release

| Target | What it does | Example |
| --- | --- | --- |
| `diff` ☸ | `diff upgrade --install` (helm-diff plugin; prints how to install it when missing) | `make diff KUBE_CONTEXT=dev` |
| `dry-run` ☸ | `upgrade --install --dry-run=server`, changes nothing | `make dry-run KUBE_CONTEXT=dev` |
| `install` ☸ ⚠ | Diff preview, question, then `upgrade --install --create-namespace`, atomic, with `--wait` | `make install KUBE_CONTEXT=dev` |
| `rollback` ☸ ⚠ | `rollback` to a revision, or the previous one | `make rollback 3 KUBE_CONTEXT=dev` |
| `uninstall` ☸ ⚠ | `uninstall --wait` | `make uninstall KUBE_CONTEXT=dev` |
| `status` ☸ | `status` | `make status KUBE_CONTEXT=dev` |
| `history` ☸ | `history` | `make history KUBE_CONTEXT=dev` |
| `values` ☸ | `get values` of the deployed release | `make values KUBE_CONTEXT=dev` |
| `manifest` ☸ | `get manifest` of the deployed release | `make manifest KUBE_CONTEXT=dev` |
| `test` ☸ | `test --logs` | `make test KUBE_CONTEXT=dev` |

### 🔐 Secrets (SOPS)

| Target | What it does | Example |
| --- | --- | --- |
| `sops-files` | Lists detected encrypted values files and whether your key opens them | `make sops-files` |
| `sops-check` | Fails if sops is missing or a file cannot be decrypted | `make sops-check` |
| `sops-edit` | `sops edit FILE` | `make sops-edit secrets.sops.yaml` |
| `sops-encrypt` | Encrypts in place with your `.sops.yaml` rules; refuses already encrypted files | `make sops-encrypt secrets.sops.yaml` |
| `sops-decrypt` ⚠ | Prints the plain text to stdout, never to disk | `make sops-decrypt secrets.sops.yaml` |

### 🛡️ Quality & Security

These run in containers, so the only thing to install is podman or docker.

| Target | What it does | Example |
| --- | --- | --- |
| `kubeconform` | `template` piped into kubeconform `-strict -summary`; CRDs without a schema are skipped | `make kubeconform` |
| `trivy` | `trivy config` on the chart | `make trivy` |
| `checkov` | checkov with `--framework helm` | `make checkov` |
| `scan` | `lint` + `kubeconform` + `trivy` | `make scan` |

### 📦 Package

| Target | What it does | Example |
| --- | --- | --- |
| `package` | `package` into `dist/` | `make package` |
| `push` | `push dist/*.tgz oci://CHART_REGISTRY` | `make push CHART_REGISTRY=ghcr.io/me/charts` |
| `registry-login` | `registry login` to the host of `CHART_REGISTRY` | `make registry-login CHART_REGISTRY=ghcr.io/me/charts` |

### 📚 Docs

| Target | What it does | Example |
| --- | --- | --- |
| `docs` | helm-docs writes the chart's `README.md` from `values.yaml` comments | `make docs` |

### 🧰 Maintenance

| Target | What it does | Example |
| --- | --- | --- |
| `pre-commit` | Fast local gate: `lint` + `kubeconform` | `make pre-commit` |
| `hook-install` | Writes `.git/hooks/pre-commit` that runs `make pre-commit` here; won't overwrite a hook unless `CONFIRM=yes` | `make hook-install` |
| `clean` ⚠ | Removes `dist/` and `OUT` (`charts/*.tgz` only with `CLEAN_DEPS=yes`) | `make clean OUT=rendered CONFIRM=yes` |
| `update-self` | Updates the Makefile from the latest release, checksum verified | `make update-self` |
| `help` | Lists the targets | `make` |

## Variables

Set them in the environment, in `.env` next to where you run make, or on the command line (`make install NAMESPACE=shop`). `.env` is optional.

| Variable | Default | Notes |
| --- | --- | --- |
| `HELM_BIN` | `helm` | Helm 3.8+ or Helm 4 (`dry-run` needs 3.13+) |
| `CHART` | `.` | Chart directory, `repo/chart` or `oci://...` reference |
| `RELEASE` | `name:` from `Chart.yaml`, else the last part of `CHART` | |
| `NAMESPACE` | `default` | |
| `KUBE_CONTEXT` | empty | Required by every cluster target. Never taken from your current context |
| `VALUES_FILES` | empty | Extra values files, space-separated, applied in order after `values.yaml` in the current directory (when it exists). Duplicates are dropped; an encrypted file listed here is decrypted in its place |
| `HELM_TIMEOUT` | `5m` | Helm's own `--timeout` for install, rollback, uninstall and test |
| `HELM_CMD_TIMEOUT` | `300s` | Outer `timeout` around every cluster call (added to `HELM_TIMEOUT` for the waiting ones). Whole seconds or `h`/`m`/`s` units |
| `HELM_MORE_ARGS` | empty | Extra flags for template, kubeconform, diff, dry-run and install (`--set`, `--version`, ...) |
| `CHART_REGISTRY` | empty | OCI registry for `push` and `registry-login`, with or without `oci://` |
| `HELM_REGISTRY_ARGS` | empty | Extra flags for `push` and `registry-login`, e.g. `--plain-http` for a local registry, `--username u --password-stdin` |
| `KUBECONFORM_K8S_VERSION` | `1.37.0` | Kubernetes version kubeconform validates against |
| `OUT` | empty | Output directory for `template`; `clean` removes it |
| `CONFIRM` | empty | `yes` skips the confirmation prompts |
| `CLEAN_DEPS` | empty | `yes` makes `clean` delete `charts/*.tgz` too |
| `CONTAINER_ENGINE` | `podman` if on PATH, else `docker` | |
| `SOPS_DECRYPT` | `auto` | `auto`, `true` (must decrypt) or `false` |
| `SOPS_VALUES_FILES` | auto-detected | Encrypted `*.sops.yaml`, `*.enc.yaml`, `secrets*.yaml`, plus encrypted files listed in `VALUES_FILES` |
| `UPDATE_CHANNEL` | `release` | `release` (checksum verified) or `master` (no checksum) |
| `MAKE_RELEASE_URL` | `https://github.com/thereisnotime/xxMake/releases/latest/download` | Where the release channel downloads from |
| `MAKE_REPOSITORY` | raw `helm/Makefile` on master | Where the master channel downloads from |
| `NO_COLOR` | empty | Any value turns colors off. They are also off when stdout is not a terminal |
| `TRIVY_CACHE_VOLUME` | `xx-trivy-cache` | Named volume mounted at `/root/.cache/trivy`, so trivy keeps its DB and checks between runs. Remove it with `podman volume rm xx-trivy-cache` |
| `KUBECONFORM_IMAGE`, `TRIVY_IMAGE`, `CHECKOV_IMAGE`, `HELMDOCS_IMAGE` | pinned tags | Tool images, all in one block at the top of the file |

## Secrets with SOPS

No helm-secrets plugin needed. The key, or the path to it, lives in `.env`, and the Makefile exports everything in `.env`, so sops finds it.

```bash
# .env
SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
# or any other key source sops understands:
# SOPS_AGE_KEY=AGE-SECRET-KEY-1...
# SOPS_KMS_ARN=arn:aws:kms:eu-west-1:111122223333:key/...
# SOPS_PGP_FP=85D77543B3D624B63CEA9E6DBC17301B491B3F21
# SOPS_DECRYPT=true   # fail instead of warn when something cannot be decrypted
KUBE_CONTEXT=kind-dev
```

Use an absolute path or `~/...` for `SOPS_AGE_KEY_FILE`. Make does not expand `$HOME` in `.env`, so the Makefile expands a leading `~` itself.

Values files named `*.sops.yaml`, `*.enc.yaml` or `secrets*.yaml` that carry sops metadata are picked up automatically, and so are encrypted files you list in `VALUES_FILES`. Before lint, template, kubeconform, diff, dry-run and install, each one is decrypted into a private temp dir (under `$XDG_RUNTIME_DIR` when set, mode 700) and passed as `-f`. Order: `values.yaml`, then `VALUES_FILES` with any encrypted file decrypted in its place, then the auto-detected encrypted files you did not list, so those win. The dir is wiped when the command exits, also on errors and Ctrl+C.

```bash
make sops-encrypt secrets.sops.yaml   # uses the creation rules in .sops.yaml
make sops-files                        # what was found, and can your key open it
make install KUBE_CONTEXT=dev          # decrypts, diffs, asks, installs, cleans up
```

```mermaid
sequenceDiagram
    actor You
    participant Make as make install
    participant Env as .env
    participant Sops as sops
    participant Tmp as private temp dir (700)
    participant Helm as helm
    You->>Make: make install KUBE_CONTEXT=dev
    Make->>Env: include and export SOPS_AGE_KEY_FILE
    Make->>Sops: sops decrypt secrets.sops.yaml
    Sops-->>Tmp: 1.yaml
    Make->>Helm: diff upgrade -f values.yaml -f 1.yaml
    Make->>You: confirm?
    Make->>Helm: upgrade --install -f values.yaml -f 1.yaml
    Make->>Tmp: trap on exit wipes the dir
```

`template` output holds the decrypted values in plain text, so it warns when SOPS is active; don't commit what it writes. `dry-run` adds `--hide-secret` when SOPS is active, and helm-diff masks Secret data in `diff` and `install`.

`SOPS_DECRYPT=auto` decrypts when it finds files, and only warns when sops is missing or a file can't be decrypted. `true` makes sops required and turns every failure into an error, including finding no encrypted files at all. `false` leaves sops out completely.

When the encrypted files sit in the chart directory, keep them out of the package with `.helmignore`:

```gitignore
# .helmignore
*.sops.yaml
*.enc.yaml
secrets*.yaml
.sops.yaml
.env
.env.*
Makefile
dist/
rendered/
```

And a `.gitignore`:

```gitignore
dist/
rendered/
charts/*.tgz
*.dec.*
.env
```

## pre-commit

`make hook-install` writes a git hook that runs `make pre-commit` (lint + kubeconform) in this directory before every commit. It refuses to replace an existing hook unless you pass `CONFIRM=yes`. The repo also ships a `.pre-commit-hooks.yaml` for the [pre-commit](https://pre-commit.com) framework with an `xxmake-helm` hook; see the root README.

## Notes

- **helm-diff.** `helm plugin install https://github.com/databus23/helm-diff`. Helm 4 verifies plugin signatures by default and helm-diff is not signed, so add `--verify=false` there.
- **Local registries.** Helm talks HTTPS to registries. For a plain HTTP one (`registry:2` on localhost) set `HELM_REGISTRY_ARGS=--plain-http`.
- **Remote charts.** `CHART=oci://...` or `repo/chart` works for template, kubeconform, diff, dry-run and install; pin the chart version with `HELM_MORE_ARGS="--version 1.2.3"`. deps, lint, package, trivy, checkov and docs need a local chart directory.
- **SELinux.** Containers run with `--security-opt label=disable` so the chart mount works on SELinux hosts and elsewhere, with podman and docker.
