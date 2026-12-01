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
- [Notes](#notes)
- [Migrating from 1.x](#migrating-from-1x)

## Install

Drop the file next to your `Dockerfile`:

```bash
curl -fsSL https://raw.githubusercontent.com/thereisnotime/xxMake/master/docker/Makefile -o Makefile
make help
make req
```

It uses podman when it is on your PATH and docker otherwise. Set `CONTAINER_ENGINE=docker` to force docker.

## Update

```bash
make update-self
```

The new file is downloaded to a temp file, checked (not empty, has a `MAKE_VERSION` line) and only replaces yours when it is newer by `sort -V`. GitHub caches raw files for about 5 minutes. Set `MAKE_REPOSITORY` to update from a fork, or from a `file://` URL when testing.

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
    lint([make lint<br/>hadolint]) --> build([make build])
    build --> test([make test<br/>container-structure-test])
    test --> scan([make scan<br/>trivy])
    scan --> push([make push])
    build --> sbom([make sbom<br/>CycloneDX])
    build --> dive([make dive])
    login([make login]) --> push
    build --> run([make run])
    run --> exec([make exec])
    build --> shell([make shell])
    up([make up]) --> logs([make logs])
    logs --> down([make down])

    classDef build fill:#4F46E5,stroke:#312E81,color:#fff
    classDef run fill:#059669,stroke:#064E3B,color:#fff
    classDef registry fill:#0891B2,stroke:#164E63,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef compose fill:#7C3AED,stroke:#4C1D95,color:#fff
    class build build
    class run,exec,shell run
    class login,push registry
    class lint,test,scan,sbom,dive qs
    class up,logs,down compose
```

`make all` runs lint, build, test and scan in that order.

## Targets

```mermaid
flowchart LR
    mk["docker/Makefile"]
    mk --> build["Build<br/>build · build-nc · build-multi · all"]
    mk --> run["Run<br/>run · build-run · shell · exec"]
    mk --> registry["Registry<br/>login · tag · push · pull"]
    mk --> qs["Quality & Security<br/>lint · megalint · test · trivy · scan<br/>sbom · dive · history · size"]
    mk --> compose["Compose<br/>up · down · logs · ps"]
    mk --> maint["Maintenance<br/>clean · prune · version · req · update-self · help"]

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
| `run` | Runs the image as `CONTAINER_NAME`, removed on exit | `make run` |
| `build-run` | build, then run | `make build-run` |
| `shell` | `sh` in a fresh container from the image | `make shell` |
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
| `version` | xxMake and engine versions | `make version` |
| `req` | Checks the engine, the socket and compose | `make req` |
| `update-self` | Updates the Makefile | `make update-self` |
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
| `CONTAINER_ENGINE` | `podman` if on PATH, else `docker` | |
| `CONTAINER_SOCK` | podman: `$XDG_RUNTIME_DIR/podman/podman.sock` (or `/run/podman/podman.sock`), docker: `/var/run/docker.sock` | Mounted into `test`, and into trivy, sbom and dive with docker |
| `CONFIRM` | empty | `yes` skips prompts |
| `NO_COLOR` | empty | Any value turns colors off |
| `HADOLINT_IMAGE`, `CST_IMAGE`, `TRIVY_IMAGE`, `DIVE_IMAGE`, `MEGALINTER_IMAGE` | pinned tags | Tool images, at the top of the file |

## Notes

- **Podman socket.** `test` talks to the engine through its API socket. With rootless podman, enable it once: `systemctl --user enable --now podman.socket`. `make req` tells you if it is missing.
- **trivy, sbom and dive** don't need the socket with podman: the image is saved to a tar in a temp dir and scanned from there (`--input` for trivy, `docker-archive://` for dive). The tool images have no podman binary, so dive's `--source podman` can't work in a container. With docker they use the socket.
- **Multi-arch with podman** needs `qemu-user-static` for foreign platforms. Push the result with `podman manifest push --all <image>`. With docker, buildx keeps the result in its cache; add `BUILD_ARGS=--push` to push it straight away.
- **SELinux.** Tool containers run with `--security-opt label=disable`, which works with podman and docker, with and without SELinux.

## Migrating from 1.x

- The default registry is `docker.io` (was `hub.docker.com`, which is not a registry) and the image name defaults to the folder name instead of `tempimage`.
- `lint` runs hadolint instead of MegaLinter; MegaLinter is still there as `megalint`.
- `run` removes the container on exit and names it `CONTAINER_NAME`.
- `clean` actually removes the image now, after asking.
- The 1.x `update-self` only works in template mode. If you copied the Makefile directly, run the `curl` from [Install](#install) once.
