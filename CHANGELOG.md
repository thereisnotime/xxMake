# Changelog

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
