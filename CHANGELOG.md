# Changelog

## 2.1.0

A new Makefile for Helm charts, verified releases, and a pile of smaller additions. As before, [xxJust](https://github.com/thereisnotime/xxJust) gets the same targets and variables.

### helm (new)

- `helm/Makefile` for charts, with Helm 3 and Helm 4. Groups: Core, Release, Secrets (SOPS), Quality & Security, Package, Docs, Maintenance.
- Every target that talks to a cluster needs `KUBE_CONTEXT` set explicitly, passes `--kube-context`, prints the context, namespace and release before changing anything, and runs under a `timeout`.
- `install` shows a diff when helm-diff is there and asks first; `rollback` and `uninstall` ask too. `CONFIRM=yes` skips the questions.
- SOPS-encrypted values files are decrypted into a private temp dir and passed as `-f`, without the helm-secrets plugin.
- kubeconform, trivy, checkov, helm-docs in containers; `package` and `push` to an OCI registry.

### Releases and update-self

- Tagging `v*` publishes `terraform.Makefile`, `docker.Makefile` and `helm.Makefile` with a `SHA256SUMS`, after checking that every version line matches the tag. The notes come from this file.
- `update-self` downloads the release asset and `SHA256SUMS` and stops on a missing file or a mismatch before comparing versions. `UPDATE_CHANNEL=master` keeps the old raw-from-master behaviour, without a checksum and with a warning. `MAKE_RELEASE_URL` overrides the download location.

### terraform

- `TF_BIN=terragrunt`: every command goes through `terragrunt run --` (terragrunt 0.80+; older releases get the command directly), and `req` reports terragrunt and the binary it wraps.
- `run-all CMD...` runs `terragrunt run --all` across a stack. `apply` and `destroy` need `CONFIRM=yes`, and `-auto-approve` is only used with `TF_AUTO_APPROVE=true`.
- `plan-md` renders the saved plan as Markdown (counts, address table, full plan in `<details>`), to stdout or `PLAN_MD=file`. Values never come from the JSON, and sensitive values stay masked.
- `pre-commit` (fmt-check, validate, tflint, trivy) and `hook-install`.
- trivy caches its DB in the `TRIVY_CACHE_VOLUME` volume; `cache-clean` removes it.
- `unlock` is now tested against a real stale lock. The README explains which backends can be force-unlocked (pg can't).

### docker

- `RUN_ARGS` for run, build-run and shell: `make run RUN_ARGS="-p 8080:80"`.
- `REGISTRY_TLS_VERIFY=false` for plain-HTTP registries with podman.
- `pre-commit` (hadolint), `hook-install`, and the trivy cache volume with `cache-clean` for trivy and sbom.

### Repo

- `.pre-commit-hooks.yaml`: `xxmake-terraform`, `xxmake-docker` and `xxmake-helm` for the pre-commit framework.
- Renovate keeps the tool images, the CI tool versions and the fixture images current; tool image bumps come as one PR.
- CI: terragrunt fixture, stale-lock unlock test, registry round trip, compose, a multi-arch build, git hooks and the pre-commit framework, update-self against a fake release, and a parity check against xxJust (`tests/parity.sh`).

## 2.0.0

A rewrite of both Makefiles. xxMake and [xxJust](https://github.com/thereisnotime/xxJust) now share the same targets, variables and behaviour.

### terraform

- Works with Terraform and OpenTofu (`TF_BIN`, auto-detected).
- Safe plan/apply: `plan` saves `tfplan`, `apply` applies it and deletes it, otherwise runs an interactive apply. `-auto-approve` is gone unless `TF_AUTO_APPROVE=true`.
- `all` stops after the plan.
- SOPS support: encrypted `*.sops.tfvars` / `*.enc.tfvars` (+ `.json`) and `.env.sops` are decrypted on the fly (dotenv in memory); new `sops-files`, `sops-check`, `sops-edit`, `sops-encrypt` and `sops-decrypt` targets.
- New targets: `reconfigure`, `fmt-check`, `test`, `version`, `tplan`, `plan-destroy`, `state-show`, `ws`, `ws-select`, `ws-new`, `output`, `show`, `lint` (tflint), `trivy`, `checkov`, `scan`, `lock`.
- Positional arguments (`make taint ADDR`) only for the targets that take them, so typos still fail; `ARGS="..."` works too. Missing arguments fail before anything runs.
- `refresh` uses `apply -refresh-only`; `tapply` is interactive; `unlock` accepts a lock ID.
- `tfsec` is a deprecated alias for `trivy`. `blastradius` and `check-awscli-version` are removed.
- `statebackup` writes to `state-backups/`. `clean` asks first and keeps the lock file unless `CLEAN_LOCK=yes`.
- `req` checks the binary version, the container engine and optional tools.

### docker

- Works with podman and docker (`CONTAINER_ENGINE`, auto-detected), including the API socket for `test` and `dive`.
- Sensible defaults: image name from the folder, OCI labels and a `:GIT_SHA` tag on build. `build` creates local `IMAGE_NAME:{IMAGE_TAG,GIT_SHA}`; `tag`/`push`/`pull` use `REGISTRY/IMAGE_NAME:...` (`docker.io` by default).
- New targets: `build-nc`, `build-multi`, `shell`, `exec`, `login`, `tag`, `sbom`, `history`, `size`, `up`, `down`, `logs`, `ps`, `prune`, `version`, `req`.
- `lint` runs hadolint; `test` runs container-structure-test from `tests/test.yml`; `trivy`, `sbom` and `dive` scan a saved tar on podman, so no socket is needed.
- `clean` removes the local and registry tags, after asking.

### Both

- `.env` is optional and every setting can be overridden from the environment or the command line.
- Help is generated from `##` comments and grouped by section.
- Tool images are pinned in one block at the top of each file.
- Colors respect `NO_COLOR` and turn off when output is not a terminal.
- `update-self` verifies the download, compares versions with `sort -V`, and still supports template mode.
- CI runs a real Terraform and OpenTofu smoke test, including SOPS, and a docker smoke test.

### Upgrading from 1.x

The 1.x `update-self` only works when the Makefile is included from a stub. If you copied it directly, download it once more with `curl`. See the migration notes in [terraform/README.md](terraform/README.md#migrating-from-1x) and [docker/README.md](docker/README.md#migrating-from-1x).
