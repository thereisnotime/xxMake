# Contributing

Thanks for helping out. A few rules keep the two projects usable.

## xxMake and xxJust stay in parity

[xxJust](https://github.com/thereisnotime/xxJust) ships the same targets as justfiles. A new target, variable or behaviour change goes into both repos, with the same name and the same semantics. Open the two pull requests together and link them.

## Adding a target

1. Put it in the right `##@` section and give it a `## description` on the target line. That comment is what `make help` shows.
2. Add `.PHONY:` for it.
3. Use `$(TF_BIN)` / `$(CONTAINER_ENGINE)`, never a hardcoded `terraform` or `docker`.
4. Third-party tools run in a container through `$(CONTAINER_RUN)`, with the image in a `*_IMAGE ?=` variable at the top of the file, pinned to a real tag (no `latest` if the project publishes versions).
5. Anything destructive goes through `$(call confirm,...)` so `CONFIRM=yes` works.
6. If it takes arguments, add it to `ARG_TARGETS` and give it a `USAGE_<target>`.
7. Add a row to the target table in the folder README, with an example.
8. Bump `MAKE_VERSION` (keep the `MAKE_VERSION := x.y.z` format, older `update-self` versions parse it) and add a CHANGELOG entry.

## Checks

```bash
make -n -f terraform/Makefile && make -f terraform/Makefile help
make -n -f docker/Makefile && make -f docker/Makefile help
TF_BIN=terraform tests/smoke-terraform.sh
TF_BIN=tofu tests/smoke-terraform.sh
shellcheck tests/*.sh
```

CI runs the same, plus a docker smoke test on `tests/docker`.

## Commits and license

Short, plain commit messages in the style of the history (`feat: ...`, `fix: ...`). By contributing you agree that your work is released under the [MIT License](LICENSE).
