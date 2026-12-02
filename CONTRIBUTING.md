# Contributing

Thanks for helping out. A few rules keep the two projects usable.

## xxMake and xxJust stay in parity

[xxJust](https://github.com/thereisnotime/xxJust) ships the same targets as justfiles. A new target, variable or behaviour change goes into both repos, with the same name and the same semantics. Open the two pull requests together and link them.

`tests/parity.sh` checks this. The same script lives in both repos:

```bash
tests/parity.sh <xxmake-dir> <xxjust-dir>
tests/parity.sh . ../xxJust
```

For terraform, docker and helm it compares the targets (Make targets with a `## ` comment against public just recipes and aliases) and the public variables (`NAME ?=` against `NAME := env("NAME", ...)`, with `MAKE_*` and `JUST_*` treated as the same). It skips a component that only one side has, with a warning, and fails on any other difference. CI runs it against xxJust's master branch, so a change that lands here first fails the parity job until its xxJust twin is merged.

## Adding a target

1. Put it in the right `##@` section and give it a `## description` on the target line. That comment is what `make help` shows, and what the parity check reads.
2. Add `.PHONY:` for it.
3. Use `$(TF)` / `$(TF_BIN)` / `$(CONTAINER_ENGINE)` / `$(HELM_BIN)`, never a hardcoded `terraform`, `docker` or `helm`. In the terraform file, `$(TF)` runs the binary (it adds `run --` for terragrunt); `$(TF_BIN)` is for messages.
4. Third-party tools run in a container through `$(CONTAINER_RUN)`, with the image in a `*_IMAGE ?=` variable at the top of the file, pinned to a real tag (no `latest` if the project publishes versions). Renovate picks it up from there.
5. Anything destructive goes through `$(call confirm,...)` so `CONFIRM=yes` works.
6. If it takes arguments, add it to `ARG_TARGETS` and give it a `USAGE_<target>`.
7. Anything in the helm file that talks to a cluster needs `KUBE_CONTEXT` and `--kube-context`, never the current context.
8. Add a row to the target table in the folder README, with an example, and update the diagram.
9. Add a CHANGELOG entry.

## Releasing

1. Bump `MAKE_VERSION` in `terraform/Makefile`, `docker/Makefile` and `helm/Makefile` to the new version. Keep the `MAKE_VERSION := x.y.z` format: older `update-self` versions parse it.
2. Add a `## x.y.z` section to [CHANGELOG.md](CHANGELOG.md). The release notes are taken from it.
3. Do the same in xxJust.
4. After merging, tag the merge commit and push the tag:

   ```bash
   git tag v2.1.0 && git push origin v2.1.0
   ```

The release workflow fails unless every version line equals the tag. It uploads `terraform.Makefile`, `docker.Makefile`, `helm.Makefile` and `SHA256SUMS`, which is what `make update-self` downloads and verifies.

## Checks

```bash
for f in */Makefile; do make -n -f "$f" >/dev/null && make -f "$f" help; done
TF_BIN=terraform tests/smoke-terraform.sh
TF_BIN=tofu tests/smoke-terraform.sh
TF_BIN=tofu tests/lock-terraform.sh          # stale lock + make unlock (python3)
TG_TF_PATH=tofu tests/smoke-terragrunt.sh    # needs terragrunt
tests/smoke-docker.sh                        # SMOKE_REGISTRY=..., SMOKE_COMPOSE=1, SMOKE_TRIVY=1 for more
tests/hooks.sh                               # PRE_COMMIT_FRAMEWORK=1 with pre-commit installed
tests/update-self.sh
tests/parity.sh . ../xxJust
shellcheck tests/*.sh
actionlint
```

CI runs the same, plus the helm smoke test against a kind cluster and a multi-arch build.

## Commits and license

Short, plain commit messages in the style of the history (`feat: ...`, `fix: ...`). By contributing you agree that your work is released under the [MIT License](LICENSE).
