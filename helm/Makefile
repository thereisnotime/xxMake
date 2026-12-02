#!make
#########################################
# xxMake - Helm Makefile
# https://github.com/thereisnotime/xxMake
#########################################
# Run `make help` for the list of targets. Every variable below can be
# overridden from the environment, a .env file or the command line.

# Path of this file, also when it is pulled in from a stub Makefile with
# `include path/to/Makefile` (template mode). Must stay the first line.
SELF := $(lastword $(MAKEFILE_LIST))

MAKE_REPOSITORY ?= https://raw.githubusercontent.com/thereisnotime/xxMake/master/helm/Makefile
MAKE_RELEASE_URL ?= https://github.com/thereisnotime/xxMake/releases/latest/download
MAKE_ASSET := helm.Makefile
UPDATE_CHANNEL ?= release
MAKE_VERSION := 2.1.0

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

HELM_BIN ?= helm
# Chart directory, or a repo/OCI reference (repo/chart, oci://host/path/chart).
CHART ?= .
NAMESPACE ?= default
# No default on purpose: cluster targets refuse to run without it.
KUBE_CONTEXT ?=
# Extra values files, space-separated. values.yaml in the current directory is
# always used first when it exists.
VALUES_FILES ?=
HELM_TIMEOUT ?= 5m
HELM_CMD_TIMEOUT ?= 300s
HELM_MORE_ARGS ?=
HELM_REGISTRY_ARGS ?=
CHART_REGISTRY ?=
KUBECONFORM_K8S_VERSION ?= 1.37.0
OUT ?=
CONFIRM ?=
CLEAN_DEPS ?=

# Release name: name from Chart.yaml, else the chart's directory/reference name.
CHART_YAML := $(wildcard $(CHART)/Chart.yaml)
ifeq ($(origin RELEASE),undefined)
RELEASE := $(or $(if $(CHART_YAML),$(shell awk '/^name:/ { gsub(/["\047]/, "", $$2); print $$2; exit }' '$(CHART_YAML)')),$(notdir $(if $(wildcard $(CHART)),$(abspath $(CHART)),$(patsubst %/,%,$(CHART)))))
endif

# SOPS. The key settings (SOPS_AGE_KEY_FILE, SOPS_AGE_KEY, SOPS_KMS_ARN,
# SOPS_PGP_FP, cloud credentials, ...) go in .env and are exported as is.
# SOPS_DECRYPT: auto = decrypt when encrypted files are found, true = must
# decrypt (fail otherwise), false = never touch sops.
SOPS_DECRYPT ?= auto
# A file counts as encrypted only when it carries sops metadata.
is_sops = grep -qE '"sops"[[:space:]]*:|^sops:' $(1)
ifeq ($(origin SOPS_VALUES_FILES),undefined)
SOPS_VALUES_FILES := $(shell for f in *.sops.yaml *.enc.yaml secrets*.yaml $(VALUES_FILES); do \
	[ -f "$$f" ] && $(call is_sops,"$$f") && echo "$$f"; done | awk '!seen[$$0]++'; true)
endif
# Make's include does not expand ~, so do it here.
$(foreach v,SOPS_AGE_KEY_FILE SOPS_AGE_SSH_PRIVATE_KEY_FILE,\
  $(if $(filter ~/%,$($(v))),$(eval override $(v) := $(patsubst ~/%,$(HOME)/%,$($(v))))))

# Tool images, bump them here.
KUBECONFORM_IMAGE ?= ghcr.io/yannh/kubeconform:v0.8.0
TRIVY_IMAGE ?= docker.io/aquasec/trivy:0.77.0
CHECKOV_IMAGE ?= docker.io/bridgecrew/checkov:3
HELMDOCS_IMAGE ?= docker.io/jnorwood/helm-docs:v1.15.1
# Named volume that keeps the trivy DB and check bundle between runs.
TRIVY_CACHE_VOLUME ?= xx-trivy-cache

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

TTY := $(if $(MAKE_TERMOUT),-t)
# Tools that work on the chart mount the chart directory, not the cwd.
CHART_RUN = $(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -v "$(abspath $(CHART)):/src" -w /src
need_local_chart = [ -f '$(CHART)/Chart.yaml' ] || $(call die,$@ needs a local chart directory; CHART=$(CHART) has no Chart.yaml)

# Helm 3 calls it --atomic, Helm 4 --rollback-on-failure. Asked once, and only
# when a recipe needs it.
HELM_MAJOR = $(eval HELM_MAJOR := $(shell $(HELM_BIN) version --template '{{.Version}}' 2>/dev/null | sed -E 's/^v?([0-9]+).*/\1/'))$(HELM_MAJOR)
ATOMIC = $(if $(filter 2 3,$(HELM_MAJOR)),--atomic,--rollback-on-failure)
# Helm 3 fails --logs when the chart deletes its test pod on success, so only Helm 4 gets it.
TEST_LOGS = $(if $(filter 2 3,$(HELM_MAJOR)),,--logs)
has_diff = $(HELM_BIN) plugin list 2>/dev/null | awk 'NR > 1 && $$1 == "diff" { f = 1 } END { exit !f }'
diff_hint = The helm-diff plugin is not installed. Install it with: $(HELM_BIN) plugin install https://github.com/databus23/helm-diff (Helm 4: add --verify=false)

# Cluster safety. Every target that talks to a cluster needs KUBE_CONTEXT and
# passes it explicitly; the current kubectl context is never used. Calls are
# wrapped in `timeout` so an unreachable API server can't hang make.
CLUSTER_TARGETS := diff dry-run install rollback uninstall status history values manifest test
$(foreach g,$(filter $(MAKECMDGOALS),$(CLUSTER_TARGETS)),\
  $(if $(strip $(KUBE_CONTEXT)),,$(error $(g) talks to a cluster and needs KUBE_CONTEXT. The current kubectl context is never used. Usage: make $(g) KUBE_CONTEXT=<context>)))
ctx_check = [ -n '$(strip $(KUBE_CONTEXT))' ] || $(call die,$@ needs KUBE_CONTEXT. The current kubectl context is never used.)
banner = printf '%bcontext=%s namespace=%s release=%s%b\n' '$(YELLOW)' '$(KUBE_CONTEXT)' '$(NAMESPACE)' '$(RELEASE)' '$(DEFAULT)' >&2
KUBE_FLAGS = --kube-context '$(KUBE_CONTEXT)' --namespace '$(NAMESPACE)'
# coreutils timeout, or gtimeout from Homebrew coreutils on macOS. Exit code
# 124 means it fired.
timeout_bin := $(shell command -v timeout 2>/dev/null || command -v gtimeout 2>/dev/null || echo timeout)
ktimeout = ktimeout() { local rc=0; '$(timeout_bin)' "$$@" || rc=$$?; \
		if [ "$$rc" -eq 124 ]; then printf '%bERROR:%b %s\n' '$(RED)' '$(DEFAULT)' "helm did not finish within $$1 and was stopped. Is the API server for $(KUBE_CONTEXT) reachable? Raise HELM_CMD_TIMEOUT if it is just slow." >&2; fi; \
		return "$$rc"; }; ktimeout
HELM_K = $(ktimeout) $(HELM_CMD_TIMEOUT) $(HELM_BIN)
# Commands that wait (--wait/--timeout) get HELM_CMD_TIMEOUT on top of
# HELM_TIMEOUT, so helm's own timeout (and its rollback) fires first.
wait_prep = secs() { local d=$$1 t=0; \
		if [[ $$d =~ ^[0-9]+$$ ]]; then echo "$$d"; return; fi; \
		while [[ $$d =~ ^([0-9]+)([hms])(.*)$$ ]]; do \
			case $${BASH_REMATCH[2]} in h) t=$$((t + BASH_REMATCH[1] * 3600)) ;; m) t=$$((t + BASH_REMATCH[1] * 60)) ;; s) t=$$((t + BASH_REMATCH[1])) ;; esac; \
			d=$${BASH_REMATCH[3]}; \
		done; \
		[ -z "$$d" ] && echo "$$t"; }; \
	a=$$(secs '$(HELM_CMD_TIMEOUT)') && b=$$(secs '$(HELM_TIMEOUT)') || $(call die,Cannot parse HELM_CMD_TIMEOUT=$(HELM_CMD_TIMEOUT) or HELM_TIMEOUT=$(HELM_TIMEOUT) (use 300s / 5m / 1h30m)); \
	kw="$$((a + b))s";
HELM_KW = $(ktimeout) "$$kw" $(HELM_BIN)

# Values files, in this order: values.yaml (when present), VALUES_FILES, then
# auto-detected SOPS files not listed there. Duplicates are dropped, and an
# encrypted file is decrypted in its place. Each entry is tagged p: (plain)
# or s: (sops) for the loop in values_prep.
uniq = $(if $(1),$(firstword $(1)) $(call uniq,$(filter-out $(firstword $(1)),$(1))))
ALL_VALUES := $(call uniq,$(wildcard values.yaml) $(VALUES_FILES) $(SOPS_VALUES_FILES))
TAGGED_VALUES := $(foreach f,$(ALL_VALUES),$(if $(filter $(f),$(SOPS_VALUES_FILES)),s,p):'$(f)')

# SOPS wrapper. $(values_prep) is a shell prefix that fills the bash array
# `vals` with `-f <file>` pairs. When SOPS is in play it first decrypts
# SOPS_VALUES_FILES into a private temp dir (wiped on exit, also on failure or
# Ctrl+C), so the rest of the recipe line can use "$${vals[@]}" as often as it
# likes while the files exist.
SOPS_OFF := $(filter false no 0,$(SOPS_DECRYPT))
SOPS_STRICT := $(filter true yes 1,$(SOPS_DECRYPT))
SOPS_ON := $(if $(SOPS_OFF),,$(strip $(SOPS_VALUES_FILES)))
sops_fail = $(if $(SOPS_STRICT),$(call die,$(1)),$(call warn,$(1) Continuing without it (SOPS_DECRYPT=auto).))

values_prep = vals=(); sops_ok=""; \
	$(if $(SOPS_ON),$(sops_prep),$(if $(SOPS_STRICT),$(call die,SOPS_DECRYPT=true but no encrypted values files were found.);)) \
	n=0; \
	for e in $(TAGGED_VALUES); do \
		f=$${e:2}; \
		case "$$e" in \
		p:*) vals+=(-f "$$f") ;; \
		s:*) \
			[ -n "$$sops_ok" ] || continue; \
			n=$$((n + 1)); out="$$sops_dir/$$n.yaml"; \
			if sops decrypt --output-type yaml "$$f" > "$$out" 2> "$$sops_dir/err"; then \
				vals+=(-f "$$out"); \
			else \
				$(call sops_fail,Could not decrypt $$f: $$(grep -m1 . "$$sops_dir/err" || true)); \
			fi ;; \
		esac; \
	done;
sops_prep = if command -v sops >/dev/null 2>&1; then \
		if [ -n "$${XDG_RUNTIME_DIR:-}" ]; then sops_dir=$$(mktemp -d -p "$$XDG_RUNTIME_DIR" xxmake-sops.XXXXXXXX); else sops_dir=$$(mktemp -d -t xxmake-sops.XXXXXXXX); fi; \
		chmod 700 "$$sops_dir"; \
		trap 'rm -rf "$$sops_dir"' EXIT; trap 'exit 130' INT; trap 'exit 143' TERM; \
		sops_ok=1; \
	else \
		$(call sops_fail,sops is not installed but SOPS files were found.); \
	fi;
sops_render_warning = $(if $(SOPS_ON),$(call warn,SOPS is active: the rendered output contains decrypted secrets in plain text. Never commit it.),:)

# Positional arguments: `make rollback 3`. Only for the targets below, so a
# typo anywhere else still fails. ARGS="..." works as well.
ARG_TARGETS := rollback sops-edit sops-encrypt sops-decrypt
ifneq ($(filter $(firstword $(MAKECMDGOALS)),$(ARG_TARGETS)),)
  ARGS := $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
  ifneq ($(strip $(ARGS)),)
    $(eval .PHONY: $(ARGS))
    $(eval $(ARGS):;@:)
  endif
endif

# Fail before anything runs when a required argument is missing.
USAGE_sops-edit := FILE
USAGE_sops-encrypt := FILE
USAGE_sops-decrypt := FILE
$(foreach g,$(filter $(MAKECMDGOALS),$(filter-out rollback,$(ARG_TARGETS))),\
  $(if $(strip $(ARGS)),,$(error $(g) needs an argument. Usage: make $(g) $(USAGE_$(g))  (or ARGS="..."))))
$(if $(filter rollback,$(MAKECMDGOALS)),$(if $(filter-out 0 1,$(words $(ARGS))),$(error rollback takes at most one argument. Usage: make rollback [REVISION])))

QARGS = $(foreach a,$(ARGS),'$(a)')

#########################################
##@ Core
#########################################
.PHONY: deps
deps: ## Build chart dependencies from Chart.lock (update when there is no lock)
	@if [ ! -f '$(CHART)/Chart.yaml' ]; then echo "CHART=$(CHART) is not a local chart, nothing to build."; exit 0; fi; \
	if [ -f '$(CHART)/Chart.lock' ]; then \
		$(call log,$(HELM_BIN) dependency build $(CHART)); \
		$(HELM_BIN) dependency build '$(CHART)'; \
	else \
		$(call log,No Chart.lock; $(HELM_BIN) dependency update $(CHART)); \
		$(HELM_BIN) dependency update '$(CHART)'; \
	fi

.PHONY: deps-update
deps-update: ## Update chart dependencies and Chart.lock
	@$(need_local_chart)
	@$(call log,$(HELM_BIN) dependency update $(CHART))
	$(HELM_BIN) dependency update '$(CHART)'

.PHONY: lint
lint: ## helm lint --strict with the values files
	@$(call log,$(HELM_BIN) lint --strict $(CHART))
	@$(values_prep) \
	$(HELM_BIN) lint --strict '$(CHART)' --namespace '$(NAMESPACE)' "$${vals[@]}"

.PHONY: template
template: ## Render the chart to stdout, or into OUT=dir
	@$(call log,$(HELM_BIN) template $(RELEASE) $(CHART)$(if $(OUT), --output-dir $(OUT))) >&2
	@$(sops_render_warning)
	@$(values_prep) \
	$(HELM_BIN) template '$(RELEASE)' '$(CHART)' --namespace '$(NAMESPACE)' "$${vals[@]}" $(HELM_MORE_ARGS) $(if $(OUT),--output-dir '$(OUT)')

.PHONY: version
version: ## Show xxMake, helm and container engine versions
	@echo "xxMake helm $(MAKE_VERSION)"
	@$(HELM_BIN) version --short 2>/dev/null || echo "$(HELM_BIN): not found"
	@$(CONTAINER_ENGINE) --version 2>/dev/null || echo "$(CONTAINER_ENGINE): not found"

.PHONY: req
req: ## Check local requirements
	@missing=0; min=3.8.0; \
	if command -v $(HELM_BIN) >/dev/null 2>&1; then \
		ver=$$($(HELM_BIN) version --template '{{.Version}}' 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1); \
		if [ "$$(printf '%s\n%s\n' "$$min" "$$ver" | sort -V | head -n1)" = "$$min" ]; then \
			printf '%bOK%b      %s %s (>= %s)\n' '$(GREEN)' '$(DEFAULT)' "$(HELM_BIN)" "$$ver" "$$min"; \
		else \
			printf '%bTOO OLD%b %s %s (need >= %s)\n' '$(RED)' '$(DEFAULT)' "$(HELM_BIN)" "$$ver" "$$min"; missing=1; \
		fi; \
	else \
		printf '%bMISSING%b %s\n' '$(RED)' '$(DEFAULT)' "$(HELM_BIN)"; missing=1; \
	fi; \
	if command -v '$(timeout_bin)' >/dev/null 2>&1; then \
		printf '%bOK%b      %s (coreutils)\n' '$(GREEN)' '$(DEFAULT)' '$(notdir $(timeout_bin))'; \
	else \
		printf '%bMISSING%b timeout or gtimeout (coreutils, needed by the cluster targets)\n' '$(RED)' '$(DEFAULT)'; missing=1; \
	fi; \
	if command -v $(CONTAINER_ENGINE) >/dev/null 2>&1; then \
		printf '%bOK%b      %s\n' '$(GREEN)' '$(DEFAULT)' "$(CONTAINER_ENGINE)"; \
	else \
		printf '%bMISSING%b %s (needed by the container based targets)\n' '$(RED)' '$(DEFAULT)' "$(CONTAINER_ENGINE)"; missing=1; \
	fi; \
	if [ -n "$(SOPS_STRICT)" ]; then \
		if command -v sops >/dev/null 2>&1; then \
			printf '%bOK%b      sops (required: SOPS_DECRYPT=$(SOPS_DECRYPT))\n' '$(GREEN)' '$(DEFAULT)'; \
		else \
			printf '%bMISSING%b sops (required: SOPS_DECRYPT=$(SOPS_DECRYPT))\n' '$(RED)' '$(DEFAULT)'; missing=1; \
		fi; \
	fi; \
	if $(has_diff); then \
		printf '%bfound%b   helm-diff plugin (optional)\n' '$(GREEN)' '$(DEFAULT)'; \
	else \
		printf '%bmissing%b helm-diff plugin (optional, used by diff and install)\n' '$(YELLOW)' '$(DEFAULT)'; \
	fi; \
	for tool in sops age kubectl git; do \
		if command -v $$tool >/dev/null 2>&1; then \
			printf '%bfound%b   %s (optional)\n' '$(GREEN)' '$(DEFAULT)' "$$tool"; \
		else \
			printf '%bmissing%b %s (optional)\n' '$(YELLOW)' '$(DEFAULT)' "$$tool"; \
		fi; \
	done; \
	if [ -n '$(strip $(KUBE_CONTEXT))' ]; then echo "KUBE_CONTEXT=$(KUBE_CONTEXT)"; else echo "KUBE_CONTEXT is not set (cluster targets will refuse to run)"; fi; \
	exit $$missing

#########################################
##@ Release
#########################################
.PHONY: diff
diff: ## Show what install would change (helm-diff plugin)
	@$(ctx_check)
	@$(has_diff) || $(call die,$(diff_hint))
	@$(banner)
	@$(values_prep) \
	$(HELM_K) diff upgrade '$(RELEASE)' '$(CHART)' --install $(KUBE_FLAGS) "$${vals[@]}" $(HELM_MORE_ARGS)

.PHONY: dry-run
dry-run: ## upgrade --install --dry-run=server (renders against the cluster, changes nothing)
	@$(ctx_check)
	@$(banner)
	@$(if $(SOPS_ON),$(call warn,SOPS is active: Secrets are hidden from the output (--hide-secret).),:)
	@$(values_prep) \
	$(HELM_K) upgrade '$(RELEASE)' '$(CHART)' --install --dry-run=server $(if $(SOPS_ON),--hide-secret) $(KUBE_FLAGS) "$${vals[@]}" $(HELM_MORE_ARGS)

.PHONY: install
install: ## Install or upgrade the release (diff first, then asks; atomic, waits)
	@$(ctx_check)
	@$(banner)
	@$(values_prep) $(wait_prep) \
	if $(has_diff); then \
		$(call log,Changes); \
		$(HELM_K) diff upgrade '$(RELEASE)' '$(CHART)' --install $(KUBE_FLAGS) "$${vals[@]}" $(HELM_MORE_ARGS) || $(call warn,helm diff failed; check the output above); \
	else \
		$(call warn,helm-diff is not installed so there is no preview. $(HELM_BIN) plugin install https://github.com/databus23/helm-diff); \
	fi; \
	$(call confirm,Install/upgrade release $(RELEASE) in context $(KUBE_CONTEXT)$(comma) namespace $(NAMESPACE)?); \
	$(call log,$(HELM_BIN) upgrade --install $(RELEASE) $(CHART) --create-namespace $(ATOMIC) --wait); \
	$(HELM_KW) upgrade '$(RELEASE)' '$(CHART)' --install --create-namespace $(ATOMIC) --wait --timeout '$(HELM_TIMEOUT)' $(KUBE_FLAGS) "$${vals[@]}" $(HELM_MORE_ARGS)

.PHONY: rollback
rollback: ## Roll back to a revision (default: the previous one): make rollback [REV]
	@$(ctx_check)
	@$(banner)
	@$(wait_prep) \
	$(call confirm,Roll back release $(RELEASE) in context $(KUBE_CONTEXT)$(comma) namespace $(NAMESPACE) to $(if $(ARGS),revision $(ARGS),the previous revision)?); \
	$(HELM_KW) rollback '$(RELEASE)' $(QARGS) --wait --timeout '$(HELM_TIMEOUT)' $(KUBE_FLAGS)

.PHONY: uninstall
uninstall: ## Uninstall the release
	@$(ctx_check)
	@$(banner)
	@$(wait_prep) \
	$(call confirm,Uninstall release $(RELEASE) from context $(KUBE_CONTEXT)$(comma) namespace $(NAMESPACE)?); \
	$(HELM_KW) uninstall '$(RELEASE)' --wait --timeout '$(HELM_TIMEOUT)' $(KUBE_FLAGS)

.PHONY: status
status: ## Show the release status
	@$(ctx_check)
	@$(banner)
	@$(HELM_K) status '$(RELEASE)' $(KUBE_FLAGS)

.PHONY: history
history: ## Show the release history
	@$(ctx_check)
	@$(banner)
	@$(HELM_K) history '$(RELEASE)' $(KUBE_FLAGS)

.PHONY: values
values: ## Show the values of the deployed release (helm get values)
	@$(ctx_check)
	@$(banner)
	@$(HELM_K) get values '$(RELEASE)' $(KUBE_FLAGS)

.PHONY: manifest
manifest: ## Show the manifest of the deployed release (helm get manifest)
	@$(ctx_check)
	@$(banner)
	@$(HELM_K) get manifest '$(RELEASE)' $(KUBE_FLAGS)

.PHONY: test
test: ## Run the release tests (helm test)
	@$(ctx_check)
	@$(banner)
	@$(wait_prep) \
	$(HELM_KW) test '$(RELEASE)' $(TEST_LOGS) --timeout '$(HELM_TIMEOUT)' $(KUBE_FLAGS)

#########################################
##@ Secrets (SOPS)
#########################################
.PHONY: sops-files
sops-files: ## List detected encrypted files and whether the current key opens them
	@files='$(strip $(SOPS_VALUES_FILES))'; \
	if [ -z "$$files" ]; then echo "No SOPS files found (*.sops.yaml, *.enc.yaml, secrets*.yaml with sops metadata)."; exit 0; fi; \
	has_sops=$$(command -v sops >/dev/null 2>&1 && echo 1 || true); \
	for f in $$files; do \
		if [ -z "$$has_sops" ]; then \
			printf '%b?%b  %s (sops not installed)\n' '$(YELLOW)' '$(DEFAULT)' "$$f"; \
		elif sops decrypt "$$f" >/dev/null 2>&1; then \
			printf '%bok%b %s\n' '$(GREEN)' '$(DEFAULT)' "$$f"; \
		else \
			printf '%b!!%b %s (cannot decrypt with the current key)\n' '$(RED)' '$(DEFAULT)' "$$f"; \
		fi; \
	done; \
	echo "SOPS_DECRYPT=$(SOPS_DECRYPT)"

.PHONY: sops-check
sops-check: ## Fail if sops is missing or a detected file cannot be decrypted
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@failed=0; \
	for f in $(SOPS_VALUES_FILES); do \
		if sops decrypt "$$f" >/dev/null 2>&1; then \
			printf '%bok%b %s\n' '$(GREEN)' '$(DEFAULT)' "$$f"; \
		else \
			printf '%b!!%b %s (cannot decrypt with the current key)\n' '$(RED)' '$(DEFAULT)' "$$f"; failed=1; \
		fi; \
	done; \
	exit $$failed

.PHONY: sops-edit
sops-edit: ## Edit an encrypted file in EDITOR: make sops-edit FILE
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@for f in $(QARGS); do sops edit "$$f"; done

.PHONY: sops-encrypt
sops-encrypt: ## Encrypt a file in place using the .sops.yaml rules: make sops-encrypt FILE
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@for f in $(QARGS); do \
		[ -f "$$f" ] || $(call die,$$f does not exist); \
		if $(call is_sops,"$$f"); then $(call die,$$f is already encrypted. Use: make sops-edit $$f); fi; \
	done; \
	dir=$$PWD; rules=""; \
	while :; do \
		if [ -f "$$dir/.sops.yaml" ] || [ -f "$$dir/.sops.yml" ]; then rules=1; break; fi; \
		[ "$$dir" = / ] && break; dir=$$(dirname "$$dir"); \
	done; \
	if [ -z "$$rules" ] && [ -z "$${SOPS_AGE_RECIPIENTS:-}$${SOPS_KMS_ARN:-}$${SOPS_PGP_FP:-}$${SOPS_GCP_KMS_IDS:-}$${SOPS_AZURE_KEYVAULT_URLS:-}$${SOPS_HC_VAULT_URIS:-}" ]; then \
		$(call die,No .sops.yaml creation rules found and no key set (SOPS_AGE_RECIPIENTS / SOPS_KMS_ARN / SOPS_PGP_FP / ...)); \
	fi
	@for f in $(QARGS); do sops encrypt -i "$$f"; done
	@$(call log,Encrypted $(ARGS))

.PHONY: sops-decrypt
sops-decrypt: ## Print a decrypted file to stdout (never to disk): make sops-decrypt FILE
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@$(call confirm,Print the decrypted contents of $(ARGS) to the terminal?)
	@for f in $(QARGS); do sops decrypt "$$f"; done

#########################################
##@ Quality & Security
#########################################
.PHONY: kubeconform
kubeconform: ## Validate the rendered manifests with kubeconform (container)
	@$(call log,helm template | kubeconform (Kubernetes $(KUBECONFORM_K8S_VERSION)))
	@$(values_prep) \
	$(HELM_BIN) template '$(RELEASE)' '$(CHART)' --namespace '$(NAMESPACE)' "$${vals[@]}" $(HELM_MORE_ARGS) \
		| $(CONTAINER_ENGINE) run --rm -i --security-opt label=disable $(KUBECONFORM_IMAGE) \
			-strict -summary -ignore-missing-schemas -kubernetes-version '$(KUBECONFORM_K8S_VERSION)' -

.PHONY: trivy
trivy: ## Scan the chart for misconfigurations with trivy config (container)
	@$(need_local_chart)
	@$(call log,trivy config $(CHART))
	$(CHART_RUN) -v '$(TRIVY_CACHE_VOLUME):/root/.cache/trivy' $(TRIVY_IMAGE) config /src

.PHONY: checkov
checkov: ## Scan the chart with checkov --framework helm (container)
	@$(need_local_chart)
	@$(call log,checkov $(CHART))
	$(CHART_RUN) $(CHECKOV_IMAGE) -d /src --framework helm

.PHONY: scan
scan: lint kubeconform trivy ## lint + kubeconform + trivy

#########################################
##@ Package
#########################################
.PHONY: package
package: ## Package the chart into dist/
	@$(need_local_chart)
	@$(call log,$(HELM_BIN) package $(CHART) -> dist/)
	@mkdir -p dist
	$(HELM_BIN) package '$(CHART)' --destination dist

.PHONY: push
push: ## Push dist/*.tgz to oci://CHART_REGISTRY
	@[ -n '$(CHART_REGISTRY)' ] || $(call die,Set CHART_REGISTRY$(comma) e.g. CHART_REGISTRY=ghcr.io/you/charts)
	@ls dist/*.tgz >/dev/null 2>&1 || $(call die,No packages in dist/. Run make package first.)
	@for pkg in dist/*.tgz; do \
		$(call log,$(HELM_BIN) push $$pkg oci://$(patsubst oci://%,%,$(CHART_REGISTRY))); \
		$(HELM_BIN) push "$$pkg" 'oci://$(patsubst oci://%,%,$(CHART_REGISTRY))' $(HELM_REGISTRY_ARGS); \
	done

.PHONY: registry-login
registry-login: ## Log in to the host of CHART_REGISTRY
	@[ -n '$(CHART_REGISTRY)' ] || $(call die,Set CHART_REGISTRY$(comma) e.g. CHART_REGISTRY=ghcr.io/you/charts)
	$(HELM_BIN) registry login '$(firstword $(subst /, ,$(patsubst oci://%,%,$(CHART_REGISTRY))))' $(HELM_REGISTRY_ARGS)

#########################################
##@ Docs
#########################################
.PHONY: docs
docs: ## Generate the chart README.md with helm-docs (container)
	@$(need_local_chart)
	@$(call log,helm-docs $(CHART))
	$(CHART_RUN) $(HELMDOCS_IMAGE)

#########################################
##@ Maintenance
#########################################
.PHONY: pre-commit
pre-commit: lint kubeconform ## Fast local gate: lint + kubeconform

.PHONY: hook-install
hook-install: ## Install a git pre-commit hook that runs make pre-commit
	@git rev-parse --git-dir >/dev/null 2>&1 || $(call die,Not inside a git repository)
	@hooks=$$(git rev-parse --git-path hooks); hook="$$hooks/pre-commit"; \
	top=$$(git rev-parse --show-toplevel); \
	dir=$$(realpath --relative-to="$$top" '$(CURDIR)'); \
	mf=$$(realpath --relative-to='$(CURDIR)' '$(firstword $(MAKEFILE_LIST))'); \
	if [ -e "$$hook" ] && [ "$(CONFIRM)" != "yes" ]; then \
		$(call die,$$hook already exists. Not overwriting it; CONFIRM=yes replaces it.); \
	fi; \
	mkdir -p "$$hooks"; \
	{ echo '#!/usr/bin/env bash'; \
	  echo '# Installed by xxMake helm (make hook-install).'; \
	  printf 'exec make --no-print-directory -C %q -f %q pre-commit\n' "$$dir" "$$mf"; } > "$$hook"; \
	chmod +x "$$hook"; \
	$(call log,Wrote $$hook (runs make -C $$dir pre-commit))

.PHONY: clean
clean: ## Remove dist/ and OUT (charts/*.tgz only with CLEAN_DEPS=yes)
	@case '$(strip $(OUT))' in .|./|/|..|../) $(call die,Refusing to remove OUT=$(OUT)) ;; esac
	@$(call confirm,Remove dist/$(if $(strip $(OUT)), and $(OUT))$(if $(filter yes,$(CLEAN_DEPS)), and $(CHART)/charts/*.tgz)?)
	rm -rf dist $(if $(strip $(OUT)),'$(OUT)')
	$(if $(filter yes,$(CLEAN_DEPS)),rm -f '$(CHART)'/charts/*.tgz)

.PHONY: update-self
update-self: ## Update this Makefile to the latest release (checksum verified)
	@target='$(SELF)'; \
	if [ "$$target" != "$(firstword $(MAKEFILE_LIST))" ]; then echo "Template mode: updating $$target"; fi; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	dl() { curl -fsSL --connect-timeout 5 -H 'Cache-Control: no-cache, no-store' -o "$$1" "$$2"; }; \
	case '$(UPDATE_CHANNEL)' in \
	release) \
		$(call log,Downloading $(MAKE_ASSET) and SHA256SUMS from $(MAKE_RELEASE_URL)); \
		dl "$$tmp/$(MAKE_ASSET)" '$(MAKE_RELEASE_URL)/$(MAKE_ASSET)' || $(call die,Download of $(MAKE_ASSET) failed); \
		dl "$$tmp/SHA256SUMS" '$(MAKE_RELEASE_URL)/SHA256SUMS' || $(call die,Could not download SHA256SUMS. Not updating without a checksum.); \
		line=$$(awk -v a='$(MAKE_ASSET)' '$$2 == a || $$2 == "*" a' "$$tmp/SHA256SUMS" | head -n1); \
		[ -n "$$line" ] || $(call die,SHA256SUMS has no entry for $(MAKE_ASSET). Not updating.); \
		if command -v sha256sum >/dev/null 2>&1; then sum=(sha256sum); else sum=(shasum -a 256); fi; \
		(cd "$$tmp" && printf '%s\n' "$$line" | "$${sum[@]}" -c --status -) || $(call die,Checksum mismatch for $(MAKE_ASSET). Not updating.); \
		$(call log,Checksum OK) ;; \
	master) \
		$(call warn,UPDATE_CHANNEL=master: downloading the unreleased file from master$(comma) without a checksum.); \
		dl "$$tmp/$(MAKE_ASSET)" '$(MAKE_REPOSITORY)' || $(call die,Download failed) ;; \
	*) $(call die,UPDATE_CHANNEL must be release or master$(comma) not '$(UPDATE_CHANNEL)') ;; \
	esac; \
	new_file="$$tmp/$(MAKE_ASSET)"; \
	[ -s "$$new_file" ] || $(call die,Downloaded file is empty); \
	new=$$(grep -m1 '^MAKE_VERSION := ' "$$new_file" | awk '{print $$3}'); \
	[ -n "$$new" ] || $(call die,Downloaded file has no MAKE_VERSION line); \
	cur=$$(grep -m1 '^MAKE_VERSION := ' "$$target" | awk '{print $$3}'); \
	printf 'Current: %b%s%b  Latest: %b%s%b\n' '$(YELLOW)' "$$cur" '$(DEFAULT)' '$(GREEN)' "$$new" '$(DEFAULT)'; \
	if [ "$$cur" = "$$new" ] || [ "$$(printf '%s\n%s\n' "$$cur" "$$new" | sort -V | tail -n1)" = "$$cur" ]; then \
		echo "Already up to date."; \
	else \
		cat "$$new_file" > "$$target"; \
		$(call log,Updated $$target to $$new); \
	fi

.PHONY: help
help: ## Show this help
	@printf 'xxMake helm %s  (HELM_BIN=%s, CONTAINER_ENGINE=%s, CHART=%s, RELEASE=%s, NAMESPACE=%s, KUBE_CONTEXT=%s)\n\nUsage: make %b<target>%b [ARGS...]\n' \
		'$(MAKE_VERSION)' '$(HELM_BIN)' '$(CONTAINER_ENGINE)' '$(CHART)' '$(RELEASE)' '$(NAMESPACE)' '$(or $(KUBE_CONTEXT),<unset>)' '$(YELLOW)' '$(DEFAULT)'
	@awk -v g='$(GREEN)' -v y='$(YELLOW)' -v d='$(DEFAULT)' \
		'/^##@ / { printf "\n%s%s%s\n", g, substr($$0, 5), d; next } \
		/^[a-zA-Z0-9_-]+:.*## / { name = $$0; sub(/:.*/, "", name); desc = $$0; sub(/^[^#]*## /, "", desc); printf "  %s%-14s%s %s\n", y, name, d, desc }' \
		'$(SELF)'

comma := ,
hash := \#
