#!make
#########################################
# xxMake - Terraform / OpenTofu Makefile
# https://github.com/thereisnotime/xxMake
#########################################
# Run `make help` for the list of targets. Every variable below can be
# overridden from the environment, a .env file or the command line.

# Path of this file, also when it is pulled in from a stub Makefile with
# `include path/to/Makefile` (template mode). Must stay the first line.
SELF := $(lastword $(MAKEFILE_LIST))

MAKE_VERSION := 2.1.0
# update-self: UPDATE_CHANNEL=release downloads the latest GitHub release asset
# and checks it against the release's SHA256SUMS. UPDATE_CHANNEL=master takes
# the file from the master branch (MAKE_REPOSITORY), without a checksum.
UPDATE_CHANNEL ?= release
MAKE_RELEASE_URL ?= https://github.com/thereisnotime/xxMake/releases/latest/download
MAKE_REPOSITORY ?= https://raw.githubusercontent.com/thereisnotime/xxMake/master/terraform/Makefile
MAKE_ASSET := terraform.Makefile

SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

# Optional .env next to where make is run.
-include .env
export

#########################################
# Settings
#########################################
ifeq ($(origin TF_BIN),undefined)
TF_BIN := $(shell command -v terraform >/dev/null 2>&1 && echo terraform || echo tofu)
endif
ifeq ($(origin CONTAINER_ENGINE),undefined)
CONTAINER_ENGINE := $(shell command -v podman >/dev/null 2>&1 && echo podman || echo docker)
endif

TF_PLAN_FILE ?= tfplan
TF_PARALLELISM ?= 20
TF_MORE_ARGS ?= -compact-warnings
TF_AUTO_APPROVE ?= false
TF_LOCK_PLATFORMS ?= linux_amd64 linux_arm64 darwin_amd64 darwin_arm64 windows_amd64
CONFIRM ?=
CLEAN_LOCK ?=

# SOPS. The key settings (SOPS_AGE_KEY_FILE, SOPS_AGE_KEY, SOPS_KMS_ARN,
# SOPS_PGP_FP, cloud credentials, ...) go in .env and are exported as is.
# SOPS_DECRYPT: auto = decrypt when encrypted files are found, true = must
# decrypt (fail otherwise), false = never touch sops.
SOPS_DECRYPT ?= auto
SOPS_DOTENV ?= .env.sops
# A file counts as encrypted only when it carries sops metadata.
is_sops = grep -qE '"sops"[[:space:]]*:|^sops:|^sops_version=' $(1)
ifeq ($(origin SOPS_VAR_FILES),undefined)
SOPS_VAR_FILES := $(shell for f in *.sops.tfvars *.enc.tfvars *.sops.tfvars.json *.enc.tfvars.json; do \
	[ -f "$$f" ] && $(call is_sops,"$$f") && echo "$$f"; done; true)
endif
# Make's include does not expand ~, so do it here.
$(foreach v,SOPS_AGE_KEY_FILE SOPS_AGE_SSH_PRIVATE_KEY_FILE,\
  $(if $(filter ~/%,$($(v))),$(eval override $(v) := $(patsubst ~/%,$(HOME)/%,$($(v))))))

# Tool images, bump them here.
TFLINT_IMAGE ?= ghcr.io/terraform-linters/tflint:v0.66.0
TRIVY_IMAGE ?= docker.io/aquasec/trivy:0.77.0
CHECKOV_IMAGE ?= docker.io/bridgecrew/checkov:3
KICS_IMAGE ?= docker.io/checkmarx/kics:v2.2.1
SEMGREP_IMAGE ?= docker.io/semgrep/semgrep:1.187.0
MEGALINTER_IMAGE ?= ghcr.io/oxsecurity/megalinter-terraform:v10
TFDOCS_IMAGE ?= quay.io/terraform-docs/terraform-docs:0.25.1
ROVER_IMAGE ?= docker.io/im2nguyen/rover:v0.3.3
INFRACOST_IMAGE ?= docker.io/infracost/infracost:0.10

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

AUTO_APPROVE := $(if $(filter true yes 1,$(TF_AUTO_APPROVE)),-auto-approve)
TTY := $(if $(MAKE_TERMOUT),-t)
CONTAINER_RUN = $(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -v "$(CURDIR):/src" -w /src
GIT_ROOT = $(shell git rev-parse --show-toplevel 2>/dev/null || pwd)

# SOPS wrapper. $(call tf,<args>) runs `$(TF_BIN) <args>`. When SOPS is in
# play it first decrypts SOPS_VAR_FILES into a private temp dir (wiped on
# exit, also on failure or Ctrl+C) and adds them as -var-file, and runs the
# exports the variables of SOPS_DOTENV when that file exists. The dotenv is
# decrypted in memory and exported in the recipe's own shell: nothing on disk,
# nothing in argv. (`sops exec-env` would read *.env.sops as binary and has no
# --input-type.) Never use this to apply a saved plan: the binary rejects
# -var-file there.
SOPS_OFF := $(filter false no 0,$(SOPS_DECRYPT))
SOPS_STRICT := $(filter true yes 1,$(SOPS_DECRYPT))
SOPS_FILES_ON := $(if $(SOPS_OFF),,$(strip $(SOPS_VAR_FILES)))
SOPS_DOTENV_ON := $(if $(SOPS_OFF),,$(wildcard $(SOPS_DOTENV)))
SOPS_ON := $(strip $(SOPS_FILES_ON) $(SOPS_DOTENV_ON))
sops_fail = $(if $(SOPS_STRICT),$(call die,$(1)),$(call warn,$(1) Continuing without it (SOPS_DECRYPT=auto).))

tf = $(if $(SOPS_ON),$(call tf_sops,$(1)),$(if $(SOPS_STRICT),$(call die,SOPS_DECRYPT=true but no encrypted files were found.),$(TF_BIN) $(1)))
tf_sops = cmd=($(TF_BIN) $(1)); \
	if command -v sops >/dev/null 2>&1; then \
		if [ -n "$${XDG_RUNTIME_DIR:-}" ]; then sops_dir=$$(mktemp -d -p "$$XDG_RUNTIME_DIR" xxmake-sops.XXXXXXXX); else sops_dir=$$(mktemp -d -t xxmake-sops.XXXXXXXX); fi; \
		chmod 700 "$$sops_dir"; \
		trap 'rm -rf "$$sops_dir"' EXIT; trap 'exit 130' INT; trap 'exit 143' TERM; \
		n=0; \
		for f in $(SOPS_FILES_ON); do \
			n=$$((n + 1)); \
			case "$$f" in *.json) ext=tfvars.json ;; *) ext=tfvars ;; esac; \
			out="$$sops_dir/$$n.$$ext"; \
			if sops decrypt "$$f" > "$$out" 2> "$$sops_dir/err"; then \
				cmd+=("-var-file=$$out"); \
			else \
				rm -f "$$out"; \
				$(call sops_fail,Could not decrypt $$f: $$(grep -m1 . "$$sops_dir/err" || true)); \
			fi; \
		done; \
		$(if $(SOPS_DOTENV_ON),$(sops_dotenv)) \
	else \
		$(call sops_fail,sops is not installed but SOPS files were found.); \
	fi; \
	"$${cmd[@]}"
sops_dotenv = if env_plain=$$(sops decrypt --input-type dotenv --output-type dotenv "$(SOPS_DOTENV_ON)" 2> "$$sops_dir/err"); then \
		while IFS= read -r line; do \
			case "$$line" in ''|'$(hash)'*) continue ;; esac; \
			export "$$line"; \
		done < <(printf '%s\n' "$$env_plain"); \
		unset env_plain line; \
	else \
		$(call sops_fail,Could not decrypt $(SOPS_DOTENV_ON): $$(grep -m1 . "$$sops_dir/err" || true)); \
	fi;
# fmt also parses *.tfvars, and an encrypted one is JSON, not HCL. When any
# exist, format an explicit file list without them; else plain fmt -recursive.
fmt_run = files=(); skipped=(); \
	while IFS= read -r -d '' f; do \
		if [[ "$$f" == *.tfvars ]] && $(call is_sops,"$$f"); then skipped+=("$$f"); else files+=("$$f"); fi; \
	done < <(find . \( -name .terraform -o -name .git \) -prune -o -type f \( -name '*.tf' -o -name '*.tfvars' -o -name '*.tftest.hcl' \) -print0); \
	if [ $${\#skipped[@]} -eq 0 ]; then \
		$(TF_BIN) fmt $(1) -recursive; \
	else \
		echo "Skipping encrypted: $${skipped[*]}"; \
		$(TF_BIN) fmt $(1) "$${files[@]}"; \
	fi

# The encrypted dotenv file needs its type spelled out; tfvars decrypt as binary/json.
sops_type_fn = sops_type() { \
	case "$$1" in "$(SOPS_DOTENV)"|*.env.sops) echo "--input-type dotenv --output-type dotenv" ;; esac; }
plan_warning = $(if $(SOPS_ON),$(call warn,$(TF_PLAN_FILE) holds the decrypted secrets in plain text. Never commit it. make apply and make clean delete it.))

# Positional arguments: `make taint aws_instance.web`. Only for the targets
# below, so a typo anywhere else still fails. ARGS="..." works as well.
ARG_TARGETS := taint untaint taintm untaintm tplan tapply rmstate mvstate statepush import state-show ws-select ws-new unlock sops-edit sops-encrypt sops-decrypt
ifneq ($(filter $(firstword $(MAKECMDGOALS)),$(ARG_TARGETS)),)
  ARGS := $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
  ifneq ($(strip $(ARGS)),)
    $(eval .PHONY: $(ARGS))
    $(eval $(ARGS):;@:)
  endif
endif

# Fail before anything runs when a required argument is missing.
USAGE_taint := ADDR...
USAGE_untaint := ADDR...
USAGE_taintm := MODULE
USAGE_untaintm := MODULE
USAGE_tplan := ADDR...
USAGE_tapply := ADDR...
USAGE_rmstate := ADDR...
USAGE_mvstate := SRC DST
USAGE_statepush := FILE
USAGE_import := ADDR ID
USAGE_state-show := ADDR
USAGE_ws-select := NAME
USAGE_ws-new := NAME
USAGE_sops-edit := FILE
USAGE_sops-encrypt := FILE
USAGE_sops-decrypt := FILE
ARG_COUNT_mvstate := 2
ARG_COUNT_import := 2
$(foreach g,$(filter $(MAKECMDGOALS),$(filter-out unlock,$(ARG_TARGETS))),\
  $(if $(strip $(ARGS)),,$(error $(g) needs an argument. Usage: make $(g) $(USAGE_$(g))  (or ARGS="...")))\
  $(if $(ARG_COUNT_$(g)),$(if $(filter $(ARG_COUNT_$(g)),$(words $(ARGS))),,$(error $(g) takes exactly $(ARG_COUNT_$(g)) arguments. Usage: make $(g) $(USAGE_$(g))))))

# Each argument single-quoted for the shell, so addresses like
# module.x["a"] or aws_instance.web[0] survive.
QARGS = $(foreach a,$(ARGS),'$(a)')

#########################################
##@ Core
#########################################
.PHONY: init
init: ## Initialize the working directory
	@$(call log,$(TF_BIN) init)
	$(TF_BIN) init

.PHONY: upgrade
upgrade: ## Init and upgrade providers and modules (init -upgrade)
	@$(call log,$(TF_BIN) init -upgrade)
	$(TF_BIN) init -upgrade

.PHONY: migrate
migrate: ## Init and migrate state to a new backend (init -migrate-state)
	@$(call log,$(TF_BIN) init -migrate-state)
	$(TF_BIN) init -migrate-state

.PHONY: reconfigure
reconfigure: ## Init and ignore the saved backend config (init -reconfigure)
	@$(call log,$(TF_BIN) init -reconfigure)
	$(TF_BIN) init -reconfigure

.PHONY: validate
validate: ## Validate the configuration
	@$(call log,$(TF_BIN) validate)
	$(TF_BIN) validate

.PHONY: fmt
fmt: ## Format all .tf files recursively
	@$(call log,$(TF_BIN) fmt)
	@$(call fmt_run,)

.PHONY: fmt-check
fmt-check: ## Check formatting without changing files (CI)
	@$(call log,$(TF_BIN) fmt -check)
	@$(call fmt_run,-check -diff)

.PHONY: test
test: ## Run the native test framework (*.tftest.hcl)
	@$(call log,$(TF_BIN) test)
	@$(call tf,test)

.PHONY: version
version: ## Show xxMake, TF_BIN and container engine versions
	@echo "xxMake terraform $(MAKE_VERSION)"
	@$(TF_BIN) version
	@$(CONTAINER_ENGINE) --version 2>/dev/null || echo "$(CONTAINER_ENGINE): not found"

.PHONY: req
req: ## Check local requirements
	@missing=0; \
	if command -v $(TF_BIN) >/dev/null 2>&1; then \
		out=$$($(TF_BIN) version | head -n1); \
		ver=$$(echo "$$out" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1); \
		case "$$out" in *OpenTofu*) min=1.6.0 ;; *) min=1.5.0 ;; esac; \
		if [ "$$(printf '%s\n%s\n' "$$min" "$$ver" | sort -V | head -n1)" = "$$min" ]; then \
			printf '%bOK%b      %s %s (>= %s)\n' '$(GREEN)' '$(DEFAULT)' "$(TF_BIN)" "$$ver" "$$min"; \
		else \
			printf '%bTOO OLD%b %s %s (need >= %s)\n' '$(RED)' '$(DEFAULT)' "$(TF_BIN)" "$$ver" "$$min"; missing=1; \
		fi; \
	else \
		printf '%bMISSING%b %s\n' '$(RED)' '$(DEFAULT)' "$(TF_BIN)"; missing=1; \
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
	for tool in fzf dot tfk8s sops age aws gcloud az; do \
		if command -v $$tool >/dev/null 2>&1; then \
			printf '%bfound%b   %s (optional)\n' '$(GREEN)' '$(DEFAULT)' "$$tool"; \
		else \
			printf '%bmissing%b %s (optional)\n' '$(YELLOW)' '$(DEFAULT)' "$$tool"; \
		fi; \
	done; \
	exit $$missing

#########################################
##@ Plan & Apply
#########################################
.PHONY: plan
plan: init fmt ## Plan and save it to TF_PLAN_FILE
	@$(call log,$(TF_BIN) plan -out=$(TF_PLAN_FILE))
	@$(call tf,plan -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) -out=$(TF_PLAN_FILE))
	@$(plan_warning)
	@printf '\n%bSaved plan to %s. Review it, then run `make apply`.%b\n' '$(YELLOW)' "$(TF_PLAN_FILE)" '$(DEFAULT)'

.PHONY: apply
apply: init ## Apply the saved plan if there is one, else apply interactively
	@if [ -f "$(TF_PLAN_FILE)" ]; then \
		$(call log,Applying saved plan $(TF_PLAN_FILE)); \
		$(TF_BIN) apply -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) "$(TF_PLAN_FILE)"; \
		rm -f "$(TF_PLAN_FILE)"; \
	else \
		$(call log,No saved plan; running an interactive $(TF_BIN) apply); \
		$(call tf,apply -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) $(AUTO_APPROVE)); \
	fi

.PHONY: tplan
tplan: init ## Targeted plan into TF_PLAN_FILE: make tplan ADDR...
	@$(call warn,-target also pulls in everything the targets depend on. Use it for exceptions only.)
	@$(call tf,plan -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) $(foreach a,$(ARGS),-target='$(a)') -out=$(TF_PLAN_FILE))
	@$(plan_warning)
	@printf '\n%bSaved targeted plan to %s. Review it, then run `make apply`.%b\n' '$(YELLOW)' "$(TF_PLAN_FILE)" '$(DEFAULT)'

.PHONY: tapply
tapply: init ## Interactive targeted apply: make tapply ADDR...
	@$(call warn,-target also pulls in everything the targets depend on. Use it for exceptions only.)
	@$(call tf,apply -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) $(AUTO_APPROVE) $(foreach a,$(ARGS),-target='$(a)'))

.PHONY: plan-destroy
plan-destroy: init ## Plan a destroy into TF_PLAN_FILE (then `make apply`)
	@$(call log,$(TF_BIN) plan -destroy -out=$(TF_PLAN_FILE))
	@$(call tf,plan -destroy -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) -out=$(TF_PLAN_FILE))
	@$(plan_warning)
	@printf '\n%bSaved destroy plan to %s. Review it, then run `make apply`.%b\n' '$(YELLOW)' "$(TF_PLAN_FILE)" '$(DEFAULT)'

.PHONY: destroy
destroy: init ## Interactive destroy
	@$(call log,$(TF_BIN) destroy)
	@$(call tf,destroy -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS) $(AUTO_APPROVE))

.PHONY: refresh
refresh: init ## Sync state with real infrastructure (apply -refresh-only)
	@$(call log,$(TF_BIN) apply -refresh-only)
	@$(call tf,apply -refresh-only -parallelism=$(TF_PARALLELISM) $(TF_MORE_ARGS))

.PHONY: all
all: init fmt validate plan ## init, fmt, validate and plan (never applies)

#########################################
##@ State
#########################################
.PHONY: state
state: ## List resources in the state
	$(TF_BIN) state list

.PHONY: state-show
state-show: ## Show one resource: make state-show ADDR
	@for addr in $(QARGS); do $(TF_BIN) state show "$$addr"; done

.PHONY: statepull
statepull: ## Print the current state, also when it is remote
	@$(TF_BIN) state pull

.PHONY: statepush
statepush: ## Push a local state file to the backend: make statepush FILE
	@$(call confirm,Overwrite the state of workspace '$$($(TF_BIN) workspace show)' with $(ARGS)?)
	$(TF_BIN) state push $(QARGS)

.PHONY: statebackup
statebackup: ## Save the state to state-backups/<workspace>_<timestamp>.tfstate
	@mkdir -p state-backups; \
	file="state-backups/$$($(TF_BIN) workspace show)_$$(date '+%Y%m%d%H%M%S').tfstate"; \
	$(TF_BIN) state pull > "$$file"; \
	$(call log,State saved to $$file)

.PHONY: rmstate
rmstate: ## Remove resources from the state (not from the cloud): make rmstate ADDR...
	@$(call confirm,Remove $(ARGS) from the state?)
	$(TF_BIN) state rm $(QARGS)

.PHONY: rmstateall
rmstateall: ## Remove every resource from the state (not from the cloud)
	@$(call confirm,Remove ALL resources from the state of workspace '$$($(TF_BIN) workspace show)'?)
	@addrs=$$($(TF_BIN) state list); \
	if [ -z "$$addrs" ]; then echo "State is already empty."; exit 0; fi; \
	echo "$$addrs" | tr '\n' '\0' | xargs -0 $(TF_BIN) state rm

.PHONY: mvstate
mvstate: ## Move/rename a resource in the state: make mvstate SRC DST
	@$(call confirm,Move $(word 1,$(ARGS)) to $(word 2,$(ARGS)) in the state?)
	$(TF_BIN) state mv $(QARGS)

.PHONY: import
import: init ## Import an existing object: make import ADDR ID
	@$(call log,$(TF_BIN) import $(ARGS))
	@$(call tf,import $(QARGS))

.PHONY: taint
taint: ## Mark resources for replacement: make taint ADDR...
	@for addr in $(QARGS); do $(TF_BIN) taint "$$addr"; done

.PHONY: untaint
untaint: ## Remove the taint from resources: make untaint ADDR...
	@for addr in $(QARGS); do $(TF_BIN) untaint "$$addr"; done

.PHONY: taintm
taintm: ## Taint every resource in a module: make taintm MODULE
	@addrs=$$($(TF_BIN) state list 'module.$(patsubst module.%,%,$(ARGS))'); \
	if [ -z "$$addrs" ]; then $(call die,No resources found in module.$(patsubst module.%,%,$(ARGS))); fi; \
	while IFS= read -r addr; do $(TF_BIN) taint "$$addr"; done <<< "$$addrs"

.PHONY: untaintm
untaintm: ## Untaint every resource in a module: make untaintm MODULE
	@addrs=$$($(TF_BIN) state list 'module.$(patsubst module.%,%,$(ARGS))'); \
	if [ -z "$$addrs" ]; then $(call die,No resources found in module.$(patsubst module.%,%,$(ARGS))); fi; \
	while IFS= read -r addr; do $(TF_BIN) untaint "$$addr" || true; done <<< "$$addrs"

.PHONY: taintfzf
taintfzf: ## Pick resources to taint with fzf (TAB for multi-select)
	@command -v fzf >/dev/null 2>&1 || $(call die,fzf is not installed)
	@$(TF_BIN) state list | fzf -m | while IFS= read -r addr; do $(TF_BIN) taint "$$addr"; done

.PHONY: untaintfzf
untaintfzf: ## Pick resources to untaint with fzf (TAB for multi-select)
	@command -v fzf >/dev/null 2>&1 || $(call die,fzf is not installed)
	@$(TF_BIN) state list | fzf -m | while IFS= read -r addr; do $(TF_BIN) untaint "$$addr"; done

.PHONY: unlock
unlock: ## Force-unlock the state; detects the lock ID if none given: make unlock [LOCK_ID]
	@id='$(strip $(ARGS))'; \
	if [ -z "$$id" ]; then \
		$(call log,Looking for a state lock...); \
		id=$$($(TF_BIN) plan -input=false -lock-timeout=0s $(TF_MORE_ARGS) 2>&1 | grep -oE 'ID:[[:space:]]+[0-9a-f-]+' | awk '{print $$2}' | head -n1 || true); \
		if [ -z "$$id" ]; then echo "No lock found."; exit 0; fi; \
	fi; \
	echo "Lock ID: $$id"; \
	$(call confirm,Force-unlock state lock $$id? Make sure nobody else is running $(TF_BIN).); \
	$(TF_BIN) force-unlock -force "$$id"

#########################################
##@ Secrets (SOPS)
#########################################
.PHONY: sops-files
sops-files: ## List detected encrypted files and whether the current key opens them
	@$(sops_type_fn); \
	files='$(strip $(SOPS_VAR_FILES) $(wildcard $(SOPS_DOTENV)))'; \
	if [ -z "$$files" ]; then echo "No SOPS files found (*.sops.tfvars, *.enc.tfvars, *.sops.tfvars.json, *.enc.tfvars.json, $(SOPS_DOTENV))."; exit 0; fi; \
	has_sops=$$(command -v sops >/dev/null 2>&1 && echo 1 || true); \
	for f in $$files; do \
		if [ -z "$$has_sops" ]; then \
			printf '%b?%b  %s (sops not installed)\n' '$(YELLOW)' '$(DEFAULT)' "$$f"; \
		elif sops decrypt $$(sops_type "$$f") "$$f" >/dev/null 2>&1; then \
			printf '%bok%b %s\n' '$(GREEN)' '$(DEFAULT)' "$$f"; \
		else \
			printf '%b!!%b %s (cannot decrypt with the current key)\n' '$(RED)' '$(DEFAULT)' "$$f"; \
		fi; \
	done; \
	echo "SOPS_DECRYPT=$(SOPS_DECRYPT)"

.PHONY: sops-check
sops-check: ## Fail if sops is missing or a detected file cannot be decrypted
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@$(sops_type_fn); \
	failed=0; \
	for f in $(SOPS_VAR_FILES) $(wildcard $(SOPS_DOTENV)); do \
		if sops decrypt $$(sops_type "$$f") "$$f" >/dev/null 2>&1; then \
			printf '%bok%b %s\n' '$(GREEN)' '$(DEFAULT)' "$$f"; \
		else \
			printf '%b!!%b %s (cannot decrypt with the current key)\n' '$(RED)' '$(DEFAULT)' "$$f"; failed=1; \
		fi; \
	done; \
	exit $$failed

.PHONY: sops-edit
sops-edit: ## Edit an encrypted file in EDITOR: make sops-edit FILE
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@$(sops_type_fn); for f in $(QARGS); do sops edit $$(sops_type "$$f") "$$f"; done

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
	@$(sops_type_fn); for f in $(QARGS); do sops encrypt $$(sops_type "$$f") -i "$$f"; done
	@$(call log,Encrypted $(ARGS))

.PHONY: sops-decrypt
sops-decrypt: ## Print a decrypted file to stdout (never to disk): make sops-decrypt FILE
	@command -v sops >/dev/null 2>&1 || $(call die,sops is not installed: https://github.com/getsops/sops)
	@$(call confirm,Print the decrypted contents of $(ARGS) to the terminal?)
	@$(sops_type_fn); for f in $(QARGS); do sops decrypt $$(sops_type "$$f") "$$f"; done

#########################################
##@ Workspaces
#########################################
.PHONY: ws
ws: ## List workspaces
	$(TF_BIN) workspace list

.PHONY: ws-select
ws-select: ## Switch workspace: make ws-select NAME
	$(TF_BIN) workspace select $(QARGS)

.PHONY: ws-new
ws-new: ## Create and switch to a workspace: make ws-new NAME
	$(TF_BIN) workspace new $(QARGS)

#########################################
##@ Inspect
#########################################
.PHONY: output
output: ## Show outputs
	$(TF_BIN) output

.PHONY: show
show: ## Show the saved plan if there is one, else the state
	@if [ -f "$(TF_PLAN_FILE)" ]; then \
		$(call log,Saved plan $(TF_PLAN_FILE)); \
		$(TF_BIN) show "$(TF_PLAN_FILE)"; \
	else \
		$(TF_BIN) show; \
	fi

.PHONY: providers
providers: ## List providers and the modules that need them
	$(TF_BIN) providers

.PHONY: info
info: ## Show version, providers, workspaces, state and outputs
	@$(call log,Version)
	@$(TF_BIN) version
	@$(call log,Providers)
	@$(TF_BIN) providers
	@$(call log,Workspaces)
	@$(TF_BIN) workspace list
	@$(call log,State)
	@$(TF_BIN) state list
	@$(call log,Outputs)
	@$(TF_BIN) output

.PHONY: console
console: ## Open the interactive console
	@$(call tf,console)

.PHONY: graph
graph: ## Render the dependency graph to graph.svg (needs graphviz)
	@command -v dot >/dev/null 2>&1 || $(call die,dot (graphviz) is not installed)
	$(TF_BIN) graph | dot -Tsvg > graph.svg
	@$(call log,Wrote graph.svg)

#########################################
##@ Quality & Security
#########################################
.PHONY: lint
lint: ## Lint with tflint (container)
	@$(call log,tflint)
	$(CONTAINER_RUN) -e GITHUB_TOKEN --entrypoint sh $(TFLINT_IMAGE) -c 'tflint --init && tflint --recursive'

.PHONY: trivy
trivy: ## Scan for misconfigurations with trivy config (container)
	@$(call log,trivy config)
	$(CONTAINER_RUN) $(TRIVY_IMAGE) config /src

.PHONY: tfsec
tfsec: ## Deprecated: tfsec is now part of trivy, runs `make trivy`
	@$(call warn,tfsec is deprecated upstream and merged into trivy. Running make trivy instead.)
	@$(MAKE) --no-print-directory -f $(SELF) trivy

.PHONY: checkov
checkov: ## Scan with checkov (container)
	@$(call log,checkov)
	$(CONTAINER_RUN) $(CHECKOV_IMAGE) -d /src --framework terraform

.PHONY: kics
kics: ## Scan with KICS (container)
	@$(call log,kics)
	$(CONTAINER_RUN) $(KICS_IMAGE) scan -p /src

.PHONY: semgrep
semgrep: ## Scan with semgrep --config auto (container)
	@$(call log,semgrep)
	$(CONTAINER_RUN) $(SEMGREP_IMAGE) semgrep scan --config auto

.PHONY: megalint
megalint: ## Run MegaLinter (terraform flavor) on the whole repo (slow)
	@$(call log,MegaLinter on $(GIT_ROOT))
	$(CONTAINER_ENGINE) run --rm $(TTY) --security-opt label=disable -e LOG_FILE=none -e REPORT_OUTPUT_FOLDER=none -v "$(GIT_ROOT):/tmp/lint" $(MEGALINTER_IMAGE)

.PHONY: scan
scan: lint trivy ## lint + trivy

#########################################
##@ Docs & Visuals
#########################################
.PHONY: docs
docs: ## Inject a terraform-docs table into README.md (container)
	@$(call log,terraform-docs)
	$(CONTAINER_RUN) $(TFDOCS_IMAGE) markdown table --output-file README.md --output-mode inject /src

.PHONY: rover
rover: init ## Visualize the plan with Rover on http://localhost:9000 (container)
	@$(call tf,plan $(TF_MORE_ARGS) -out=rover.tfplan)
	$(TF_BIN) show -json rover.tfplan > plan.json
	@rm -f rover.tfplan
	@$(if $(SOPS_ON),$(call warn,plan.json holds the decrypted secrets in plain text. Never commit it. make clean removes it.),:)
	@$(call log,Rover on http://localhost:9000 (Ctrl+C to stop))
	@if command -v xdg-open >/dev/null 2>&1; then (sleep 3; xdg-open http://localhost:9000 >/dev/null 2>&1) & fi
	$(CONTAINER_ENGINE) run --rm $(if $(MAKE_TERMOUT),-it) --security-opt label=disable -p 9000:9000 -v "$(CURDIR)/plan.json:/src/plan.json" $(ROVER_IMAGE) -planJSONPath=plan.json

.PHONY: cost
cost: ## Estimate costs with infracost (container; needs an API key)
	@$(call log,infracost breakdown)
	$(CONTAINER_RUN) -e INFRACOST_API_KEY $(if $(wildcard $(HOME)/.config/infracost),-v "$(HOME)/.config/infracost:/root/.config/infracost") $(INFRACOST_IMAGE) breakdown --path /src --show-skipped

.PHONY: infracost
infracost: cost ## Alias for cost

#########################################
##@ Maintenance
#########################################
.PHONY: lock
lock: init ## Update .terraform.lock.hcl for all TF_LOCK_PLATFORMS
	$(TF_BIN) providers lock $(foreach p,$(TF_LOCK_PLATFORMS),-platform=$(p))

.PHONY: clean
clean: ## Remove .terraform, plan files and generated files (lock file only with CLEAN_LOCK=yes)
	@$(call confirm,Remove .terraform$(comma) $(TF_PLAN_FILE)$(comma) plan.json$(comma) graph.svg and .infracost$(if $(filter yes,$(CLEAN_LOCK)), and .terraform.lock.hcl)?)
	rm -rf .terraform "$(TF_PLAN_FILE)" plan.json graph.svg .infracost
	$(if $(filter yes,$(CLEAN_LOCK)),rm -f .terraform.lock.hcl)

.PHONY: tfk8s
tfk8s: ## Convert Kubernetes input.yaml to converted.tf (needs tfk8s)
	@command -v tfk8s >/dev/null 2>&1 || $(call die,tfk8s is not installed: https://github.com/jrhouston/tfk8s)
	tfk8s -f input.yaml -o converted.tf

.PHONY: update-self
update-self: ## Update this Makefile to the latest release (checksum verified)
	@target='$(SELF)'; \
	if [ "$$target" != "$(firstword $(MAKEFILE_LIST))" ]; then echo "Template mode: updating $$target"; fi; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	get() { curl -fsSL --connect-timeout 5 -H 'Cache-Control: no-cache, no-store' -o "$$2" "$$1"; }; \
	file="$$tmp/$(MAKE_ASSET)"; \
	case '$(UPDATE_CHANNEL)' in \
	release) \
		get '$(MAKE_RELEASE_URL)/$(MAKE_ASSET)' "$$file" || $(call die,Download of $(MAKE_RELEASE_URL)/$(MAKE_ASSET) failed); \
		get '$(MAKE_RELEASE_URL)/SHA256SUMS' "$$tmp/SHA256SUMS" || $(call die,Could not download SHA256SUMS. Not updating.); \
		line=$$(awk -v a='$(MAKE_ASSET)' '$$2 == a || $$2 == "*" a' "$$tmp/SHA256SUMS"); \
		[ -n "$$line" ] || $(call die,SHA256SUMS has no entry for $(MAKE_ASSET). Not updating.); \
		if command -v sha256sum >/dev/null 2>&1; then sum=(sha256sum); else sum=(shasum -a 256); fi; \
		(cd "$$tmp" && printf '%s\n' "$$line" | "$${sum[@]}" -c --status -) || $(call die,Checksum mismatch for $(MAKE_ASSET). Not updating.); \
		echo "Checksum OK." ;; \
	master) \
		$(call warn,UPDATE_CHANNEL=master takes the file from the master branch without a checksum.); \
		get '$(MAKE_REPOSITORY)' "$$file" || $(call die,Download of $(MAKE_REPOSITORY) failed) ;; \
	*) $(call die,UPDATE_CHANNEL must be release or master) ;; \
	esac; \
	[ -s "$$file" ] || $(call die,Downloaded file is empty); \
	new=$$(grep -m1 '^MAKE_VERSION := ' "$$file" | awk '{print $$3}'); \
	[ -n "$$new" ] || $(call die,Downloaded file has no MAKE_VERSION line); \
	cur=$$(grep -m1 '^MAKE_VERSION := ' "$$target" | awk '{print $$3}'); \
	printf 'Current: %b%s%b  Latest: %b%s%b\n' '$(YELLOW)' "$$cur" '$(DEFAULT)' '$(GREEN)' "$$new" '$(DEFAULT)'; \
	if [ "$$cur" = "$$new" ] || [ "$$(printf '%s\n%s\n' "$$cur" "$$new" | sort -V | tail -n1)" = "$$cur" ]; then \
		echo "Already up to date."; \
	else \
		cat "$$file" > "$$target"; \
		$(call log,Updated $$target to $$new); \
	fi

.PHONY: help
help: ## Show this help
	@printf 'xxMake terraform %s  (TF_BIN=%s, CONTAINER_ENGINE=%s)\n\nUsage: make %b<target>%b [ARGS...]\n' \
		'$(MAKE_VERSION)' '$(TF_BIN)' '$(CONTAINER_ENGINE)' '$(YELLOW)' '$(DEFAULT)'
	@awk -v g='$(GREEN)' -v y='$(YELLOW)' -v d='$(DEFAULT)' \
		'/^##@ / { printf "\n%s%s%s\n", g, substr($$0, 5), d; next } \
		/^[a-zA-Z0-9_-]+:.*## / { name = $$0; sub(/:.*/, "", name); desc = $$0; sub(/^[^#]*## /, "", desc); printf "  %s%-14s%s %s\n", y, name, d, desc }' \
		'$(SELF)'

comma := ,
hash := \#
