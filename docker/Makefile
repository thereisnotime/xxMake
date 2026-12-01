#!make
#########################################
# xxMake - Docker / Podman Makefile
# https://github.com/thereisnotime/xxMake
#########################################
# Run `make help` for the list of targets. Every variable below can be
# overridden from the environment, a .env file or the command line.

# Path of this file, also when it is pulled in from a stub Makefile with
# `include path/to/Makefile` (template mode). Must stay the first line.
SELF := $(lastword $(MAKEFILE_LIST))

MAKE_REPOSITORY := https://raw.githubusercontent.com/thereisnotime/xxMake/master/docker/Makefile
MAKE_VERSION := 2.0.0

SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

# Optional .env next to where make is run.
-include .env
export

#########################################
# Settings
#########################################
ifeq ($(origin CONTAINER_ENGINE),undefined)
CONTAINER_ENGINE := $(shell command -v podman >/dev/null 2>&1 && echo podman || echo docker)
endif
ifeq ($(origin CONTAINER_SOCK),undefined)
ifeq ($(notdir $(CONTAINER_ENGINE)),podman)
CONTAINER_SOCK := $(firstword $(wildcard $(XDG_RUNTIME_DIR)/podman/podman.sock) /run/podman/podman.sock)
else
CONTAINER_SOCK := /var/run/docker.sock
endif
endif
ifeq ($(origin IMAGE_NAME),undefined)
IMAGE_NAME := $(shell basename "$(CURDIR)" | tr '[:upper:]' '[:lower:]')
endif
ifeq ($(origin GIT_SHA),undefined)
GIT_SHA := $(shell git rev-parse --short HEAD 2>/dev/null)
endif

IMAGE_TAG ?= latest
REGISTRY ?= docker.io
DOCKERFILE ?= Dockerfile
BUILD_CONTEXT ?= .
BUILD_ARGS ?=
PLATFORMS ?= linux/amd64,linux/arm64
COMPOSE_FILE ?= compose.yaml
CONTAINER_NAME ?= $(IMAGE_NAME)
CONFIRM ?=

# Tool images, bump them here.
HADOLINT_IMAGE ?= docker.io/hadolint/hadolint:v2.15.1
CST_IMAGE ?= ghcr.io/googlecontainertools/container-structure-test:1.22.1
TRIVY_IMAGE ?= docker.io/aquasec/trivy:0.77.0
DIVE_IMAGE ?= docker.io/wagoodman/dive:v0.13
MEGALINTER_IMAGE ?= ghcr.io/oxsecurity/megalinter-ci_light:v10

IMAGE := $(REGISTRY)/$(IMAGE_NAME):$(IMAGE_TAG)
IMAGE_SHA := $(if $(GIT_SHA),$(REGISTRY)/$(IMAGE_NAME):$(GIT_SHA))

#########################################
# Internals
#########################################
# Colors only on a terminal and when NO_COLOR is not set.
ifeq ($(if $(NO_COLOR),,$(MAKE_TERMOUT)),)
GREEN :=
YELLOW :=
RED :=
DEFAULT :=
else
GREEN := \033[0;32m
YELLOW := \033[0;33m
RED := \033[0;31m
DEFAULT := \033[0m
endif

log = printf '%b==>%b %s\n' '$(GREEN)' '$(DEFAULT)' "$(1)"
warn = printf '%bWARN:%b %s\n' '$(YELLOW)' '$(DEFAULT)' "$(1)" >&2
die = { printf '%bERROR:%b %s\n' '$(RED)' '$(DEFAULT)' "$(1)" >&2; exit 1; }
confirm = if [ "$(CONFIRM)" != "yes" ]; then \
		printf '%b%s%b [y/N] ' '$(YELLOW)' "$(1)" '$(DEFAULT)'; \
		read -r reply; \
		case "$$reply" in y|Y|yes|YES) ;; *) echo "Aborted."; exit 1 ;; esac; \
	fi
need_sock = [ -S "$(CONTAINER_SOCK)" ] || $(call die,No socket at $(CONTAINER_SOCK). For rootless podman run: systemctl --user enable --now podman.socket)

IS_PODMAN := $(filter podman,$(notdir $(CONTAINER_ENGINE)))
TTY := $(if $(MAKE_TERMOUT),-t)
IT := $(if $(MAKE_TERMOUT),-it,-i)
CONTAINER_RUN = $(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -v "$(CURDIR):/src" -w /src
GIT_ROOT = $(shell git rev-parse --show-toplevel 2>/dev/null || pwd)
GIT_URL = $(shell git config --get remote.origin.url 2>/dev/null | sed -E 's#^git@([^:]+):#https://\1/#; s#\.git$$##')
BUILD_DATE = $(shell date -u +%Y-%m-%dT%H:%M:%SZ)

BUILD_FLAGS = -f "$(DOCKERFILE)" \
	--label org.opencontainers.image.created=$(BUILD_DATE) \
	$(if $(GIT_SHA),--label org.opencontainers.image.revision=$(GIT_SHA)) \
	$(if $(GIT_URL),--label org.opencontainers.image.source=$(GIT_URL)) \
	$(BUILD_ARGS)

# trivy against the local image. With podman the image is saved to a tar and
# scanned with --input, so no socket is needed.
define trivy_image
	@$(CONTAINER_ENGINE) image inspect "$(IMAGE)" >/dev/null 2>&1 || $(call die,$(IMAGE) not found. Run `make build` first.)
	@if [ -n "$(IS_PODMAN)" ]; then \
		tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
		$(CONTAINER_ENGINE) save -o "$$tmp/image.tar" "$(IMAGE)"; \
		$(CONTAINER_RUN) -v "$$tmp:/scan" $(TRIVY_IMAGE) image --input /scan/image.tar $(1); \
	else \
		$(CONTAINER_RUN) -v "$(CONTAINER_SOCK):/var/run/docker.sock" $(TRIVY_IMAGE) image $(1) "$(IMAGE)"; \
	fi
endef

#########################################
##@ Build
#########################################
.PHONY: build
build: ## Build IMAGE (also tagged :GIT_SHA) with OCI labels
	@$(call log,Building $(IMAGE)$(if $(IMAGE_SHA), and $(IMAGE_SHA)))
	$(CONTAINER_ENGINE) build $(BUILD_FLAGS) -t "$(IMAGE)" $(if $(IMAGE_SHA),-t "$(IMAGE_SHA)") $(BUILD_CONTEXT)

.PHONY: build-nc
build-nc: ## Build without cache
	@$(call log,Building $(IMAGE) without cache)
	$(CONTAINER_ENGINE) build --no-cache $(BUILD_FLAGS) -t "$(IMAGE)" $(if $(IMAGE_SHA),-t "$(IMAGE_SHA)") $(BUILD_CONTEXT)

.PHONY: build-multi
build-multi: ## Build for all PLATFORMS (podman manifest / docker buildx)
	@$(call log,Building $(IMAGE) for $(PLATFORMS))
ifneq ($(IS_PODMAN),)
	@$(CONTAINER_ENGINE) manifest rm "$(IMAGE)" >/dev/null 2>&1 || $(CONTAINER_ENGINE) rmi "$(IMAGE)" >/dev/null 2>&1 || true
	$(CONTAINER_ENGINE) build --platform $(PLATFORMS) --manifest "$(IMAGE)" $(BUILD_FLAGS) $(BUILD_CONTEXT)
	@echo "Push it with: $(CONTAINER_ENGINE) manifest push --all $(IMAGE)"
else
	$(CONTAINER_ENGINE) buildx build --platform $(PLATFORMS) $(BUILD_FLAGS) -t "$(IMAGE)" $(if $(IMAGE_SHA),-t "$(IMAGE_SHA)") $(BUILD_CONTEXT)
	@echo "buildx keeps multi-platform results in its cache. Add BUILD_ARGS=--push to push them."
endif

.PHONY: all
all: lint build test scan ## lint, build, test and scan

#########################################
##@ Run
#########################################
.PHONY: run
run: ## Run IMAGE as CONTAINER_NAME (removed on exit)
	$(CONTAINER_ENGINE) run --rm $(IT) --name "$(CONTAINER_NAME)" "$(IMAGE)"

.PHONY: build-run
build-run: build ## Build, then run
	$(CONTAINER_ENGINE) run --rm $(IT) --name "$(CONTAINER_NAME)" "$(IMAGE)"

.PHONY: shell
shell: ## Start a shell in a new container from IMAGE
	$(CONTAINER_ENGINE) run --rm -it --entrypoint sh "$(IMAGE)"

.PHONY: exec
exec: ## Open a shell in the running CONTAINER_NAME
	$(CONTAINER_ENGINE) exec -it "$(CONTAINER_NAME)" sh

#########################################
##@ Registry
#########################################
.PHONY: login
login: ## Log in to REGISTRY
	$(CONTAINER_ENGINE) login $(REGISTRY)

.PHONY: tag
tag: ## Tag a local IMAGE_NAME:IMAGE_TAG (built elsewhere) as IMAGE and :GIT_SHA
	$(CONTAINER_ENGINE) tag "$(IMAGE_NAME):$(IMAGE_TAG)" "$(IMAGE)"
	$(if $(IMAGE_SHA),$(CONTAINER_ENGINE) tag "$(IMAGE_NAME):$(IMAGE_TAG)" "$(IMAGE_SHA)")

.PHONY: push
push: ## Push IMAGE and the :GIT_SHA tag
	$(CONTAINER_ENGINE) push "$(IMAGE)"
	$(if $(IMAGE_SHA),@if $(CONTAINER_ENGINE) image inspect "$(IMAGE_SHA)" >/dev/null 2>&1; then $(CONTAINER_ENGINE) push "$(IMAGE_SHA)"; else $(call warn,$(IMAGE_SHA) not built; skipping it); fi)

.PHONY: pull
pull: ## Pull IMAGE
	$(CONTAINER_ENGINE) pull "$(IMAGE)"

#########################################
##@ Quality & Security
#########################################
.PHONY: lint
lint: ## Lint DOCKERFILE with hadolint (container)
	@$(call log,hadolint $(DOCKERFILE))
	$(CONTAINER_RUN) $(HADOLINT_IMAGE) hadolint "$(DOCKERFILE)"

.PHONY: megalint
megalint: ## Run MegaLinter (ci_light flavor) on the whole repo (slow)
	@$(call log,MegaLinter on $(GIT_ROOT))
	$(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -e LOG_FILE=none -e REPORT_OUTPUT_FOLDER=none -v "$(GIT_ROOT):/tmp/lint" $(MEGALINTER_IMAGE)

.PHONY: test
test: ## Run container-structure-test with tests/test.yml
	@[ -f tests/test.yml ] || $(call die,tests/test.yml not found. See https://github.com/GoogleContainerTools/container-structure-test)
	@$(need_sock)
	@$(call log,container-structure-test on $(IMAGE))
	$(CONTAINER_RUN) -v "$(CONTAINER_SOCK):/var/run/docker.sock" $(CST_IMAGE) test --image "$(IMAGE)" --config /src/tests/test.yml

.PHONY: trivy
trivy: ## Scan IMAGE for vulnerabilities with trivy (container)
	@$(call log,trivy image $(IMAGE))
	$(call trivy_image,)

.PHONY: scan
scan: trivy ## Alias for trivy

.PHONY: sbom
sbom: ## Write a CycloneDX SBOM of IMAGE to sbom.cdx.json
	@$(call log,SBOM for $(IMAGE))
	$(call trivy_image,--format cyclonedx --output /src/sbom.cdx.json)
	@$(call log,Wrote sbom.cdx.json)

.PHONY: dive
dive: ## Check layer efficiency with dive (CI mode)
	@$(need_sock)
	@$(call log,dive $(IMAGE))
	$(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -e CI=true -v "$(CONTAINER_SOCK):/var/run/docker.sock" $(DIVE_IMAGE) "$(IMAGE)"

.PHONY: history
history: ## Show the layer history of IMAGE
	$(CONTAINER_ENGINE) history "$(IMAGE)"

.PHONY: size
size: ## Show the size of every local tag of IMAGE_NAME
	@$(CONTAINER_ENGINE) images --format '{{.Repository}}:{{.Tag}}  {{.Size}}' "$(REGISTRY)/$(IMAGE_NAME)"

#########################################
##@ Compose
#########################################
.PHONY: up
up: ## Start the COMPOSE_FILE stack in the background
	$(CONTAINER_ENGINE) compose -f "$(COMPOSE_FILE)" up -d

.PHONY: down
down: ## Stop the COMPOSE_FILE stack
	$(CONTAINER_ENGINE) compose -f "$(COMPOSE_FILE)" down

.PHONY: logs
logs: ## Follow the stack logs
	$(CONTAINER_ENGINE) compose -f "$(COMPOSE_FILE)" logs -f

.PHONY: ps
ps: ## List the stack containers
	$(CONTAINER_ENGINE) compose -f "$(COMPOSE_FILE)" ps

#########################################
##@ Maintenance
#########################################
.PHONY: clean
clean: ## Remove the image tags built by this Makefile
	@$(call confirm,Remove $(IMAGE)$(if $(IMAGE_SHA), and $(IMAGE_SHA))?)
	-$(CONTAINER_ENGINE) rmi "$(IMAGE)" $(if $(IMAGE_SHA),"$(IMAGE_SHA)")

.PHONY: prune
prune: ## Remove dangling images and stopped containers
	@$(call confirm,Remove ALL dangling images and stopped containers (not only this project)?)
	$(CONTAINER_ENGINE) container prune -f
	$(CONTAINER_ENGINE) image prune -f

.PHONY: version
version: ## Show xxMake and container engine versions
	@echo "xxMake docker $(MAKE_VERSION)"
	@$(CONTAINER_ENGINE) --version 2>/dev/null || echo "$(CONTAINER_ENGINE): not found"

.PHONY: req
req: ## Check local requirements
	@missing=0; \
	if command -v $(CONTAINER_ENGINE) >/dev/null 2>&1; then \
		printf '%bOK%b      %s\n' '$(GREEN)' '$(DEFAULT)' "$$($(CONTAINER_ENGINE) --version)"; \
	else \
		printf '%bMISSING%b %s\n' '$(RED)' '$(DEFAULT)' "$(CONTAINER_ENGINE)"; missing=1; \
	fi; \
	if [ -S "$(CONTAINER_SOCK)" ]; then \
		printf '%bOK%b      socket %s\n' '$(GREEN)' '$(DEFAULT)' "$(CONTAINER_SOCK)"; \
	else \
		printf '%bmissing%b socket %s (needed by test and dive; podman: systemctl --user enable --now podman.socket)\n' '$(YELLOW)' '$(DEFAULT)' "$(CONTAINER_SOCK)"; \
	fi; \
	if $(CONTAINER_ENGINE) compose version >/dev/null 2>&1; then \
		printf '%bfound%b   compose (optional)\n' '$(GREEN)' '$(DEFAULT)'; \
	else \
		printf '%bmissing%b compose (optional)\n' '$(YELLOW)' '$(DEFAULT)'; \
	fi; \
	for tool in git curl; do \
		if command -v $$tool >/dev/null 2>&1; then \
			printf '%bfound%b   %s (optional)\n' '$(GREEN)' '$(DEFAULT)' "$$tool"; \
		else \
			printf '%bmissing%b %s (optional)\n' '$(YELLOW)' '$(DEFAULT)' "$$tool"; \
		fi; \
	done; \
	exit $$missing

.PHONY: update-self
update-self: ## Update this Makefile to the latest release
	@target='$(SELF)'; \
	if [ "$$target" != "$(firstword $(MAKEFILE_LIST))" ]; then echo "Template mode: updating $$target"; fi; \
	tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
	curl -fsSL --connect-timeout 5 -H 'Cache-Control: no-cache, no-store' -o "$$tmp" '$(MAKE_REPOSITORY)' || $(call die,Download failed); \
	[ -s "$$tmp" ] || $(call die,Downloaded file is empty); \
	new=$$(grep -m1 '^MAKE_VERSION := ' "$$tmp" | awk '{print $$3}'); \
	[ -n "$$new" ] || $(call die,Downloaded file has no MAKE_VERSION line); \
	cur=$$(grep -m1 '^MAKE_VERSION := ' "$$target" | awk '{print $$3}'); \
	printf 'Current: %b%s%b  Latest: %b%s%b\n' '$(YELLOW)' "$$cur" '$(DEFAULT)' '$(GREEN)' "$$new" '$(DEFAULT)'; \
	if [ "$$cur" = "$$new" ] || [ "$$(printf '%s\n%s\n' "$$cur" "$$new" | sort -V | tail -n1)" = "$$cur" ]; then \
		echo "Already up to date."; \
	else \
		cat "$$tmp" > "$$target"; \
		$(call log,Updated $$target to $$new); \
	fi

.PHONY: help
help: ## Show this help
	@printf 'xxMake docker %s  (IMAGE=%s, CONTAINER_ENGINE=%s)\n\nUsage: make %b<target>%b\n' \
		'$(MAKE_VERSION)' '$(IMAGE)' '$(CONTAINER_ENGINE)' '$(YELLOW)' '$(DEFAULT)'
	@awk -v g='$(GREEN)' -v y='$(YELLOW)' -v d='$(DEFAULT)' \
		'/^##@ / { printf "\n%s%s%s\n", g, substr($$0, 5), d; next } \
		/^[a-zA-Z0-9_-]+:.*## / { name = $$0; sub(/:.*/, "", name); desc = $$0; sub(/^[^#]*## /, "", desc); printf "  %s%-12s%s %s\n", y, name, d, desc }' \
		'$(SELF)'
