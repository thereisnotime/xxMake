# terraform

A Makefile for Terraform and OpenTofu layers. It wraps the commands you run every day, adds a plan/apply flow that never applies something you did not review, runs linters and scanners in containers, and decrypts SOPS secrets on the fly.

Same targets, same variables and same behaviour as the justfile in [xxJust](https://github.com/thereisnotime/xxJust/tree/master/terraform).

## Contents

- [Install](#install)
- [Update](#update)
- [Template mode](#template-mode)
- [The safe workflow](#the-safe-workflow)
- [Targets](#targets)
- [Variables](#variables)
- [Secrets with SOPS](#secrets-with-sops)
- [Notes](#notes)
- [Migrating from 1.x](#migrating-from-1x)

## Install

Drop the file next to your `main.tf`:

```bash
curl -fsSL https://raw.githubusercontent.com/thereisnotime/xxMake/master/terraform/Makefile -o Makefile
make help
make req      # checks the binary, the container engine and optional tools
```

It picks `terraform` when it is on your PATH and falls back to `tofu`. Force either one with `TF_BIN=tofu make plan` or `TF_BIN=tofu` in `.env`.

Needs GNU Make 4.x, bash, curl, and podman or docker for the container based targets.

## Update

```bash
make update-self
```

It downloads the latest file to a temp file, checks that it is not empty and has a `MAKE_VERSION` line, compares versions with `sort -V`, and only replaces your copy when the download is newer. GitHub caches raw files for about 5 minutes. Set `MAKE_REPOSITORY` to update from a fork, or from a `file://` URL when testing.

## Template mode

With several layers in one repo, keep one copy of the Makefile and put a stub in each layer:

```make
#!make
include ../../lib/terraform.mk
```

Every target works from the layer directory, and `make update-self` updates the included file, not the stub.

```mermaid
sequenceDiagram
    actor You
    participant Stub as layers/app/Makefile (stub)
    participant Lib as lib/terraform.mk
    participant GH as GitHub raw
    You->>Stub: make update-self
    Stub->>Lib: include, recipe runs with SELF = lib/terraform.mk
    Lib->>GH: curl MAKE_REPOSITORY into a temp file
    GH-->>Lib: latest Makefile
    Lib->>Lib: not empty? has a MAKE_VERSION line?
    alt download is newer (sort -V)
        Lib->>Lib: overwrite lib/terraform.mk
        Lib-->>You: Updated to the new version
    else same or older
        Lib-->>You: Already up to date
    end
```

## The safe workflow

Nothing is applied without you seeing it first. `plan` saves the plan to `TF_PLAN_FILE` (`tfplan`), `apply` applies exactly that file and then deletes it. Without a saved plan, `apply` runs the normal interactive apply, so the binary shows the diff and asks. `-auto-approve` is only added when you set `TF_AUTO_APPROVE=true`, which is meant for CI.

```mermaid
flowchart LR
    init([make init]) --> fmt([make fmt]) --> validate([make validate]) --> plan([make plan])
    plan --> file[("tfplan")]
    tplan(["make tplan ADDR..."]) --> file
    pdestroy([make plan-destroy]) --> file
    file --> review{"you review<br/>the plan"}
    review -- looks right --> apply([make apply])
    review -- needs work --> plan
    apply --> done["applied, tfplan deleted"]
    refresh(["make refresh<br/>apply -refresh-only"]) --> prompt{"binary asks<br/>yes/no"}
    nofile(["make apply<br/>without tfplan"]) --> prompt

    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef planapply fill:#059669,stroke:#064E3B,color:#fff
    classDef neutral fill:#475569,stroke:#1E293B,color:#fff
    class init,fmt,validate core
    class plan,tplan,pdestroy,apply,refresh,nofile planapply
    class file,review,done,prompt neutral
```

`make all` runs init, fmt, validate and plan. It stops there.

## Targets

```mermaid
flowchart LR
    mk["terraform/Makefile"]
    mk --> core["Core<br/>init · upgrade · migrate · reconfigure<br/>validate · fmt · fmt-check · test · version · req"]
    mk --> pa["Plan & Apply<br/>plan · apply · tplan · tapply<br/>plan-destroy · destroy · refresh · all"]
    mk --> state["State<br/>state · state-show · statepull · statepush · statebackup<br/>rmstate · rmstateall · mvstate · import<br/>taint · untaint · taintm · untaintm · taintfzf · untaintfzf · unlock"]
    mk --> secrets["Secrets (SOPS)<br/>sops-files · sops-check · sops-edit<br/>sops-encrypt · sops-decrypt"]
    mk --> ws["Workspaces<br/>ws · ws-select · ws-new"]
    mk --> inspect["Inspect<br/>output · show · providers · info · console · graph"]
    mk --> qs["Quality & Security<br/>lint · trivy · tfsec · checkov · kics<br/>semgrep · megalint · scan"]
    mk --> docs["Docs & Visuals<br/>docs · rover · cost · infracost"]
    mk --> maint["Maintenance<br/>lock · clean · tfk8s · update-self · help"]

    classDef root fill:#1F2937,stroke:#111827,color:#fff
    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef planapply fill:#059669,stroke:#064E3B,color:#fff
    classDef state fill:#D97706,stroke:#78350F,color:#fff
    classDef secrets fill:#CA8A04,stroke:#713F12,color:#fff
    classDef ws fill:#0891B2,stroke:#164E63,color:#fff
    classDef inspect fill:#7C3AED,stroke:#4C1D95,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    classDef docs fill:#DB2777,stroke:#831843,color:#fff
    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    class mk root
    class core core
    class pa planapply
    class state state
    class secrets secrets
    class ws ws
    class inspect inspect
    class qs qs
    class docs docs
    class maint maint
```

Targets that take arguments read them as extra words: `make taint aws_instance.web`. `ARGS="..."` works too, and is the way to go when an argument has the same name as a target (`make ws-new ARGS=test`). A missing argument fails before anything runs. Addresses are quoted for you, so `make state-show 'module.app.aws_instance.web["a"]'` works.

Targets marked with ⚠ ask for confirmation. `CONFIRM=yes` skips the question.

### 🧱 Core

| Target | What it does | Example |
| --- | --- | --- |
| `init` | `init` | `make init` |
| `upgrade` | `init -upgrade` | `make upgrade` |
| `migrate` | `init -migrate-state` | `make migrate` |
| `reconfigure` | `init -reconfigure` | `make reconfigure` |
| `validate` | `validate` | `make validate` |
| `fmt` | `fmt -recursive` | `make fmt` |
| `fmt-check` | `fmt -check -recursive -diff`, for CI | `make fmt-check` |
| `test` | `test` (`*.tftest.hcl`) | `make test` |
| `version` | xxMake, binary and engine versions | `make version` |
| `req` | Checks the binary (terraform >= 1.5, tofu >= 1.6), the engine, and optional tools | `make req` |

### 🚀 Plan & Apply

| Target | What it does | Example |
| --- | --- | --- |
| `plan` | init + fmt, then `plan -out=tfplan` | `make plan` |
| `apply` | Applies `tfplan` and deletes it; without one, interactive apply | `make apply` |
| `tplan` | Targeted plan into `tfplan` | `make tplan module.db aws_iam_role.app` |
| `tapply` | Interactive targeted apply | `make tapply aws_instance.web` |
| `plan-destroy` | `plan -destroy -out=tfplan`, then `make apply` | `make plan-destroy` |
| `destroy` | Interactive destroy | `make destroy` |
| `refresh` | `apply -refresh-only`, interactive | `make refresh` |
| `all` | init, fmt, validate, plan. Never applies | `make all` |

`-target` pulls in everything the targeted resources depend on, so `tplan`/`tapply` print a warning. Use them for exceptions, not as a habit.

### 🗃️ State

| Target | What it does | Example |
| --- | --- | --- |
| `state` | `state list` | `make state` |
| `state-show` | `state show` | `make state-show aws_instance.web` |
| `statepull` | Prints the state, remote or local | `make statepull > state.json` |
| `statepush` ⚠ | `state push FILE` | `make statepush state-backups/default_20260101120000.tfstate` |
| `statebackup` | Saves to `state-backups/<workspace>_<timestamp>.tfstate` | `make statebackup` |
| `rmstate` ⚠ | `state rm` (the real object stays) | `make rmstate aws_instance.old` |
| `rmstateall` ⚠ | Removes every address from the state | `make rmstateall` |
| `mvstate` ⚠ | `state mv SRC DST` | `make mvstate aws_instance.a aws_instance.b` |
| `import` | `import ADDR ID` | `make import aws_s3_bucket.logs my-logs-bucket` |
| `taint` | Marks resources for replacement | `make taint aws_instance.web` |
| `untaint` | Removes the taint | `make untaint aws_instance.web` |
| `taintm` | Taints every resource in a module | `make taintm app` |
| `untaintm` | Untaints every resource in a module | `make untaintm module.app` |
| `taintfzf` | Pick resources to taint with fzf (TAB = multi) | `make taintfzf` |
| `untaintfzf` | Pick resources to untaint with fzf | `make untaintfzf` |
| `unlock` ⚠ | `force-unlock`; finds the lock ID itself when you give none | `make unlock` or `make unlock 1b2c3d4e-...` |

### 🔐 Secrets (SOPS)

| Target | What it does | Example |
| --- | --- | --- |
| `sops-files` | Lists detected encrypted files and whether your key opens them | `make sops-files` |
| `sops-check` | Fails if sops is missing or a file cannot be decrypted | `make sops-check` |
| `sops-edit` | `sops edit FILE` | `make sops-edit secrets.sops.tfvars` |
| `sops-encrypt` | Encrypts in place with your `.sops.yaml` rules; refuses already encrypted files | `make sops-encrypt secrets.sops.tfvars` |
| `sops-decrypt` ⚠ | Prints the plain text to stdout, never to disk | `make sops-decrypt secrets.sops.tfvars` |

### 🗂️ Workspaces

| Target | What it does | Example |
| --- | --- | --- |
| `ws` | `workspace list` | `make ws` |
| `ws-select` | `workspace select NAME` | `make ws-select staging` |
| `ws-new` | `workspace new NAME` | `make ws-new feature-x` |

### 🔎 Inspect

| Target | What it does | Example |
| --- | --- | --- |
| `output` | `output` | `make output` |
| `show` | Shows `tfplan` if there is one, else the state | `make show` |
| `providers` | `providers` | `make providers` |
| `info` | Version, providers, workspaces, state and outputs | `make info` |
| `console` | `console` (with SOPS variables loaded) | `make console` |
| `graph` | `graph` rendered to `graph.svg` (needs graphviz) | `make graph` |

### 🛡️ Quality & Security

All of these run in containers, so the only thing to install is podman or docker.

| Target | What it does | Example |
| --- | --- | --- |
| `lint` | tflint, `--init` then `--recursive` | `make lint` |
| `trivy` | `trivy config` misconfiguration scan | `make trivy` |
| `tfsec` | Deprecated alias, runs `trivy` | `make tfsec` |
| `checkov` | checkov on the terraform framework | `make checkov` |
| `kics` | KICS scan | `make kics` |
| `semgrep` | `semgrep scan --config auto` | `make semgrep` |
| `megalint` | MegaLinter terraform flavor on the whole repo (slow) | `make megalint` |
| `scan` | `lint` + `trivy` | `make scan` |

### 📚 Docs & Visuals

| Target | What it does | Example |
| --- | --- | --- |
| `docs` | terraform-docs table injected into `README.md` | `make docs` |
| `rover` | Plans, then serves Rover on http://localhost:9000 | `make rover` |
| `cost` | infracost breakdown | `make cost` |
| `infracost` | Alias for `cost` | `make infracost` |

### 🧰 Maintenance

| Target | What it does | Example |
| --- | --- | --- |
| `lock` | `providers lock` for every platform in `TF_LOCK_PLATFORMS` | `make lock` |
| `clean` ⚠ | Removes `.terraform`, `tfplan`, `plan.json`, `graph.svg`, `.infracost` (lock file only with `CLEAN_LOCK=yes`) | `make clean CONFIRM=yes` |
| `tfk8s` | Converts `input.yaml` to `converted.tf` (needs tfk8s) | `make tfk8s` |
| `update-self` | Updates the Makefile | `make update-self` |
| `help` | Lists the targets | `make` |

## Variables

Set them in the environment, in `.env` next to where you run make, or on the command line (`make plan TF_PARALLELISM=50`). `.env` is optional.

| Variable | Default | Notes |
| --- | --- | --- |
| `TF_BIN` | `terraform` if on PATH, else `tofu` | |
| `TF_PLAN_FILE` | `tfplan` | Saved plan used by plan/apply/show |
| `TF_PARALLELISM` | `20` | |
| `TF_MORE_ARGS` | `-compact-warnings` | Passed to plan, apply, destroy and refresh |
| `TF_AUTO_APPROVE` | `false` | `true` adds `-auto-approve` to apply, tapply and destroy. CI only |
| `TF_LOCK_PLATFORMS` | `linux_amd64 linux_arm64 darwin_amd64 darwin_arm64 windows_amd64` | Used by `lock` |
| `CONFIRM` | empty | `yes` skips the confirmation prompts |
| `CLEAN_LOCK` | empty | `yes` makes `clean` delete `.terraform.lock.hcl` too |
| `CONTAINER_ENGINE` | `podman` if on PATH, else `docker` | |
| `SOPS_DECRYPT` | `auto` | `auto`, `true` (must decrypt) or `false` |
| `SOPS_VAR_FILES` | auto-detected | Encrypted `*.sops.tfvars`, `*.enc.tfvars`, `*.sops.tfvars.json`, `*.enc.tfvars.json` |
| `SOPS_DOTENV` | `.env.sops` | Encrypted dotenv, its variables are exported for the binary |
| `NO_COLOR` | empty | Any value turns colors off. They are also off when stdout is not a terminal |
| `TFLINT_IMAGE`, `TRIVY_IMAGE`, `CHECKOV_IMAGE`, `KICS_IMAGE`, `SEMGREP_IMAGE`, `MEGALINTER_IMAGE`, `TFDOCS_IMAGE`, `ROVER_IMAGE`, `INFRACOST_IMAGE` | pinned tags | Tool images, all in one block at the top of the file |

## Secrets with SOPS

The key, or the path to it, lives in `.env`. The Makefile exports everything in `.env`, so sops and the sops provider find it without any extra step.

```bash
# .env
SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
# or any other key source sops understands:
# SOPS_AGE_KEY=AGE-SECRET-KEY-1...
# SOPS_KMS_ARN=arn:aws:kms:eu-west-1:111122223333:key/...
# SOPS_PGP_FP=85D77543B3D624B63CEA9E6DBC17301B491B3F21
# SOPS_DECRYPT=true   # fail instead of warn when something cannot be decrypted
```

Use an absolute path or `~/...` for `SOPS_AGE_KEY_FILE`. Make does not expand `$HOME` in `.env`, so the Makefile expands a leading `~` itself.

**1. The sops provider.** With `data "sops_file"` from [carlpett/sops](https://registry.terraform.io/providers/carlpett/sops/latest), the provider decrypts at plan time. Exporting the key is all it needs, so there is nothing else to configure.

**2. Encrypted tfvars.** Files named `*.sops.tfvars`, `*.enc.tfvars`, `*.sops.tfvars.json` or `*.enc.tfvars.json` that carry sops metadata are picked up automatically. Before plan, tplan, plan-destroy, apply (without a saved plan), tapply, destroy, refresh, console, import and test, each one is decrypted into a private temp dir (under `$XDG_RUNTIME_DIR` when set, mode 700) and passed as `-var-file`. The dir is wiped when the command exits, also on errors and Ctrl+C. Applying a saved plan never gets `-var-file`, the values are already in the plan.

```bash
make sops-encrypt secrets.sops.tfvars   # uses the creation rules in .sops.yaml
make sops-files                          # what was found, and can your key open it
make plan                                # decrypts, plans, cleans up
```

**3. Encrypted dotenv.** If `.env.sops` exists, it is decrypted in memory and its variables are exported for the binary, so `TF_VAR_*` values and provider credentials come from it without touching the disk or showing up in the process list. (`sops exec-env` would read `.env.sops` as binary because of the extension, and has no `--input-type`.) `sops-edit` and `sops-encrypt` pass the dotenv type for `*.env.sops` files.

```mermaid
sequenceDiagram
    actor You
    participant Make as make plan
    participant Env as .env
    participant Sops as sops
    participant Tmp as private temp dir (700)
    participant TF as terraform / tofu
    You->>Make: make plan
    Make->>Env: include and export SOPS_AGE_KEY_FILE
    Make->>Sops: sops decrypt secrets.sops.tfvars
    Sops-->>Tmp: 1.tfvars
    Make->>TF: plan -var-file=1.tfvars -out=tfplan
    TF-->>Make: plan saved
    Make->>Tmp: trap on exit wipes the dir
    Make-->>You: warning that tfplan holds secrets in plain text
```

A saved plan contains the decrypted values in plain text. Never commit it; `make apply` deletes it after use and `make clean` removes it. A `.gitignore` for a layer:

```gitignore
.terraform/
tfplan
plan.json
graph.svg
.infracost/
state-backups/
*.dec.*
.env
```

`SOPS_DECRYPT=auto` decrypts when it finds files, and only warns when sops is missing or a file can't be decrypted. `true` makes sops required and turns every failure into an error, including finding no encrypted files at all. `false` leaves sops out completely.

## Notes

- **Podman socket.** None of the terraform targets need a container socket. If you use the docker Makefile too, enable it once with `systemctl --user enable --now podman.socket`.
- **Infracost.** `make cost` needs an API key: either `INFRACOST_API_KEY` in `.env`, or `infracost auth login` once so that `~/.config/infracost/credentials.yml` exists. The directory is mounted into the container when it exists.
- **Rover** decrypts SOPS files like plan does and writes `plan.json` next to your code. With SOPS that file holds the secrets in plain text (it warns you); `make clean` removes it.
- **SELinux.** Containers run with `--security-opt label=disable` so the project mount works on SELinux hosts and elsewhere, with podman and docker.

## Migrating from 1.x

- `apply`, `tapply` and `destroy` no longer pass `-auto-approve`. Use `make plan` then `make apply`, or set `TF_AUTO_APPROVE=true` in CI.
- `make all` no longer applies. It stops after the plan.
- `tfsec` runs `trivy config` now, tfsec itself is deprecated upstream.
- `blastradius` and `check-awscli-version` are gone.
- `refresh` uses `apply -refresh-only`, the old `refresh` command is deprecated.
- `statebackup` writes to `state-backups/<workspace>_<timestamp>.tfstate` instead of the layer root.
- `clean` asks first and keeps `.terraform.lock.hcl` unless `CLEAN_LOCK=yes`.
- `.env` is optional now, and every setting can be overridden.
- The 1.x `update-self` only works in template mode. If you copied the Makefile directly, run the `curl` from [Install](#install) once; from 2.0.0 on `make update-self` works in both setups.
