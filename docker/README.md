# docker

A Makefile for container image projects. Build, run, test, scan and push an image with podman or docker, and drive a compose stack, without installing hadolint, trivy, dive or container-structure-test locally: they all run in containers.

Same targets, same variables and same behaviour as the justfile in [xxJust](https://github.com/thereisnotime/xxJust/tree/master/docker).

## Contents

- [Install](#install)
- [Update](#update)
- [Template mode](#template-mode)
- [Pipeline](#pipeline)
- [Targets](#targets)
- [Variables](#variables)
- [Local registry](#local-registry)
- [Pre-commit](#pre-commit)
- [Notes](#notes)
- [Migrating from 1.x](#migrating-from-1x)

## Install

Drop the file next to your `Dockerfile`. The release asset comes with a checksum:

```bash
curl -fsSLO https://github.com/thereisnotime/xxMake/releases/latest/download/docker.Makefile
curl -fsSL https://github.com/thereisnotime/xxMake/releases/latest/download/SHA256SUMS | sha256sum -c --ignore-missing
mv docker.Makefile Makefile
make help
make req
```

It uses podman when it is on your PATH and docker otherwise. Set `CONTAINER_ENGINE=docker` to force docker.

## Update

```bash
make update-self
```

It downloads `docker.Makefile` and `SHA256SUMS` from the latest GitHub release and only goes on when the checksum matches; a missing `SHA256SUMS` or a mismatch stops it with your file untouched. Then it compares versions with `sort -V` and replaces your copy only when the release is newer. `UPDATE_CHANNEL=master` takes the file from the master branch (`MAKE_REPOSITORY`) without a checksum, with a warning. `MAKE_RELEASE_URL` points the release channel at a fork or a `file://` directory. The flow is drawn in the [terraform README](../terraform/README.md#update).

## Template mode

Keep one copy for many images and put a stub next to each `Dockerfile`:

```make
#!make
include ../../lib/docker.mk
```

`make update-self` from any stub updates `lib/docker.mk`.

## Pipeline

```mermaid
flowchart LR
    hook([git commit<br/>hook-install]) --> pc([make pre-commit])
    pc --> lint([make lint<br/>hadolint])
    lint --> build([make build])
    build --> test([make test<br/>container-structure-test])
    test --> scan([make scan<br/>trivy])
    scan --> push([make push])
    build --> sbom([make sbom<br/>CycloneDX])
    build --> dive([make dive])
    login([make login]) --> push
    build --> run([make run<br/>RUN_ARGS])
    run --> exec([make exec])
    build --> shell([make shell])
    up([make up]) --> logs([make logs])
    logs --> down([make down])

    classDef build fill:#4F46E5,stroke:#312E81,color:#fff
    classDef run fill:#059669,stroke:#064E3B,color:#fff
    classDef registry fill:#0891B2,stroke:#164E63,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef compose fill:#7C3AED,stroke:#4C1D95,color:#fff
    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    class build build
    class run,exec,shell run
    class login,push registry
    class pc,lint,test,scan,sbom,dive qs
    class up,logs,down compose
    class hook maint
```

`make all` runs lint, build, test and scan in that order.

## Targets

```mermaid
flowchart LR
    mk["docker/Makefile"]
    mk --> build["Build<br/>build · build-nc · build-multi · all"]
    mk --> run["Run<br/>run · build-run · shell · exec"]
    mk --> registry["Registry<br/>login · tag · push · pull"]
    mk --> qs["Quality & Security<br/>lint · megalint · test · trivy · scan<br/>sbom · dive · history · size · pre-commit"]
    mk --> compose["Compose<br/>up · down · logs · ps"]
    mk --> maint["Maintenance<br/>clean · prune · cache-clean · hook-install<br/>version · req · update-self · help"]

    classDef root fill:#1F2937,stroke:#111827,color:#fff
    classDef build fill:#4F46E5,stroke:#312E81,color:#fff
    classDef run fill:#059669,stroke:#064E3B,color:#fff
    classDef registry fill:#0891B2,stroke:#164E63,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef compose fill:#7C3AED,stroke:#4C1D95,color:#fff
    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    class mk root
    class build build
    class run run
    class registry registry
    class qs qs
    class compose compose
    class maint maint
```

`build` creates the local image `IMAGE_NAME:IMAGE_TAG` (the folder name and `latest` by default) and, inside a git repo, `IMAGE_NAME:GIT_SHA`. run, test and the scanners use the local image. `tag` copies both to `REGISTRY/IMAGE_NAME:...`, which `push` and `pull` use. Targets marked with ⚠ ask first; `CONFIRM=yes` skips the question.

### 🏗️ Build

| Target | What it does | Example |
| --- | --- | --- |
| `build` | Builds with OCI labels (revision, created, source) and tags `:IMAGE_TAG` and `:GIT_SHA` | `make build IMAGE_TAG=1.2.0` |
| `build-nc` | Same, without cache | `make build-nc` |
| `build-multi` | All `PLATFORMS`: podman builds a manifest list, docker uses buildx | `make build-multi PLATFORMS=linux/amd64,linux/arm64` |
| `all` | lint, build, test, scan | `make all` |

### ▶️ Run

| Target | What it does | Example |
| --- | --- | --- |
| `run` | Runs the image as `CONTAINER_NAME`, removed on exit, with `RUN_ARGS` | `make run RUN_ARGS="-p 8080:80 -e LOG_LEVEL=debug"` |
| `build-run` | build, then run (with `RUN_ARGS`) | `make build-run RUN_ARGS="-v ./data:/data"` |
| `shell` | `sh` in a fresh container from the image (with `RUN_ARGS`) | `make shell RUN_ARGS="-e DEBUG=1"` |
| `exec` | `sh` inside the running `CONTAINER_NAME` | `make exec` |

### 📦 Registry

| Target | What it does | Example |
| --- | --- | --- |
| `login` | Logs in to `REGISTRY` | `make login REGISTRY=ghcr.io` |
| `tag` | Tags the local `:IMAGE_TAG` and `:GIT_SHA` as `REGISTRY/IMAGE_NAME:...` | `make tag REGISTRY=ghcr.io/me` |
| `push` | Runs `tag`, then pushes `REGISTRY/IMAGE_NAME:IMAGE_TAG` and `:GIT_SHA` | `make push REGISTRY=ghcr.io/me` |
| `pull` | Pulls `REGISTRY/IMAGE_NAME:IMAGE_TAG` and tags it locally so `run` works | `make pull` |

### 🛡️ Quality & Security

| Target | What it does | Example |
| --- | --- | --- |
| `lint` | hadolint on `DOCKERFILE` (picks up `.hadolint.yaml`) | `make lint` |
| `megalint` | MegaLinter on the whole repo (slow) | `make megalint` |
| `test` | container-structure-test with `tests/test.yml` | `make test` |
| `trivy` | Vulnerability scan of the image | `make trivy` |
| `scan` | Alias for `trivy` | `make scan` |
| `sbom` | CycloneDX SBOM to `sbom.cdx.json` | `make sbom` |
| `dive` | Layer efficiency check in CI mode | `make dive` |
| `history` | Layer history | `make history` |
| `size` | Size of every local tag of the image | `make size` |
| `pre-commit` | Fast local gate: `lint` (hadolint) | `make pre-commit` |

A minimal `tests/test.yml`:

```yaml
schemaVersion: "2.0.0"
commandTests:
  - name: "app starts"
    command: "my-app"
    args: ["--version"]
    expectedOutput: ["1\\.2\\."]
```

### 🧩 Compose

| Target | What it does | Example |
| --- | --- | --- |
| `up` | `compose up -d` | `make up` |
| `down` | `compose down` | `make down` |
| `logs` | `compose logs -f` | `make logs` |
| `ps` | `compose ps` | `make ps COMPOSE_FILE=compose.dev.yaml` |

### 🧰 Maintenance

| Target | What it does | Example |
| --- | --- | --- |
| `clean` ⚠ | Removes the local and `REGISTRY` tags (`:IMAGE_TAG` and `:GIT_SHA`) | `make clean` |
| `prune` ⚠ | Removes dangling images and stopped containers (all of them, not only this project's) | `make prune` |
| `cache-clean` ⚠ | Removes the trivy cache volume (`TRIVY_CACHE_VOLUME`). `clean` never touches it | `make cache-clean` |
| `hook-install` | Writes `.git/hooks/pre-commit` that runs `make pre-commit` in this folder. Won't overwrite a hook without `CONFIRM=yes` | `make hook-install` |
| `version` | xxMake and engine versions | `make version` |
| `req` | Checks the engine, the socket and compose | `make req` |
| `update-self` | Updates the Makefile from the latest release, checksum verified | `make update-self` |
| `help` | Lists the targets | `make` |

## Variables

Environment, `.env` (optional) or command line all work.

| Variable | Default | Notes |
| --- | --- | --- |
| `IMAGE_NAME` | folder name, lowercased | |
| `IMAGE_TAG` | `latest` | |
| `REGISTRY` | `docker.io` | Only used by tag, push and pull. Include your namespace, e.g. `ghcr.io/me` |
| `DOCKERFILE` | `Dockerfile` | |
| `BUILD_CONTEXT` | `.` | |
| `BUILD_ARGS` | empty | Extra build flags, e.g. `--build-arg VERSION=1.2.0` |
| `PLATFORMS` | `linux/amd64,linux/arm64` | For `build-multi` |
| `GIT_SHA` | short `HEAD` SHA, empty outside git | Extra tag |
| `COMPOSE_FILE` | `compose.yaml` | |
| `CONTAINER_NAME` | `IMAGE_NAME` | Used by `run` and `exec` |
| `RUN_ARGS` | empty | Extra `run` flags for run, build-run and shell: ports, env, volumes |
| `REGISTRY_TLS_VERIFY` | `true` | `false` adds `--tls-verify=false` to podman login, push and pull (plain-HTTP registry). Ignored with docker |
| `TRIVY_CACHE_VOLUME` | `xx-trivy-cache` | Named volume for trivy's DB, used by trivy and sbom and shared with the terraform and helm files. Empty = no cache |
| `UPDATE_CHANNEL` | `release` | `release` (checksum verified) or `master` (no checksum) |
| `MAKE_RELEASE_URL` | `https://github.com/thereisnotime/xxMake/releases/latest/download` | Where `update-self` gets `docker.Makefile` and `SHA256SUMS` |
| `MAKE_REPOSITORY` | raw `master/docker/Makefile` | Used by `UPDATE_CHANNEL=master` |
| `CONTAINER_ENGINE` | `podman` if on PATH, else `docker` | |
| `CONTAINER_SOCK` | podman: `$XDG_RUNTIME_DIR/podman/podman.sock` (or `/run/podman/podman.sock`), docker: `/var/run/docker.sock` | Mounted into `test`, and into trivy, sbom and dive with docker |
| `CONFIRM` | empty | `yes` skips prompts |
| `NO_COLOR` | empty | Any value turns colors off |
| `HADOLINT_IMAGE`, `CST_IMAGE`, `TRIVY_IMAGE`, `DIVE_IMAGE`, `MEGALINTER_IMAGE` | pinned tags | Tool images, at the top of the file |

## Local registry

A throwaway registry is handy for trying `tag`, `push` and `pull`:

```bash
podman run -d --name registry -p 5000:5000 docker.io/library/registry:2
make build push clean pull run REGISTRY=localhost:5000/me REGISTRY_TLS_VERIFY=false CONFIRM=yes
```

podman refuses plain HTTP unless told otherwise, hence `REGISTRY_TLS_VERIFY=false`. docker allows `localhost` out of the box and reads other insecure registries from its daemon config, so the variable does nothing there.

## Pre-commit

`make pre-commit` runs hadolint. `make hook-install` writes a git hook that runs it on every commit, or use the [pre-commit](https://pre-commit.com) framework:

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/thereisnotime/xxMake
    rev: v2.1.0
    hooks:
      - id: xxmake-docker
        args: [-C, images/api]     # folder with the Makefile
```

## Notes

- **Podman socket.** `test` talks to the engine through its API socket. With rootless podman, enable it once: `systemctl --user enable --now podman.socket`. `make req` tells you if it is missing.
- **trivy cache.** trivy and sbom mount the `TRIVY_CACHE_VOLUME` volume at `/root/.cache/trivy`, so the vulnerability DB is downloaded once per machine. `make cache-clean` drops it.
- **trivy, sbom and dive** don't need the socket with podman: the image is saved to a tar in a temp dir and scanned from there (`--input` for trivy, `docker-archive://` for dive). The tool images have no podman binary, so dive's `--source podman` can't work in a container. With docker they use the socket.
- **Multi-arch with podman** needs `qemu-user-static` for foreign platforms. Push the result with `podman manifest push --all <image>`. With docker, buildx keeps the result in its cache; add `BUILD_ARGS=--push` to push it straight away.
- **SELinux.** Tool containers run with `--security-opt label=disable`, which works with podman and docker, with and without SELinux.

## Migrating from 1.x

- The default registry is `docker.io` (was `hub.docker.com`, which is not a registry) and the image name defaults to the folder name instead of `tempimage`.
- `lint` runs hadolint instead of MegaLinter; MegaLinter is still there as `megalint`.
- `run` removes the container on exit and names it `CONTAINER_NAME`.
- `clean` actually removes the image now, after asking.
- The 1.x `update-self` only works in template mode. If you copied the Makefile directly, run the `curl` from [Install](#install) once.
