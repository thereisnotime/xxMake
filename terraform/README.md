# terraform

A Makefile for Terraform and OpenTofu layers, and for Terragrunt units. It wraps the commands you run every day, adds a plan/apply flow that never applies something you did not review, runs linters and scanners in containers, and decrypts SOPS secrets on the fly.

Same targets, same variables and same behaviour as the justfile in [xxJust](https://github.com/thereisnotime/xxJust/tree/master/terraform).

## Contents

- [Install](#install)
- [Update](#update)
- [Template mode](#template-mode)
- [The safe workflow](#the-safe-workflow)
- [Targets](#targets)
- [Variables](#variables)
- [Secrets with SOPS](#secrets-with-sops)
- [Terragrunt](#terragrunt)
- [Plan as Markdown](#plan-as-markdown)
- [Pre-commit](#pre-commit)
- [Stuck state locks](#stuck-state-locks)
- [Notes](#notes)
- [Migrating from 1.x](#migrating-from-1x)

## Install

Drop the file next to your `main.tf`. The release asset comes with a checksum:

```bash
curl -fsSLO https://github.com/thereisnotime/xxMake/releases/latest/download/terraform.Makefile
curl -fsSL https://github.com/thereisnotime/xxMake/releases/latest/download/SHA256SUMS | sha256sum -c --ignore-missing
mv terraform.Makefile Makefile
make help
make req      # checks the binary, the container engine and optional tools
```

It picks `terraform` when it is on your PATH and falls back to `tofu`. Force either one with `TF_BIN=tofu make plan` or `TF_BIN=tofu` in `.env`. `TF_BIN=terragrunt` works too, see [Terragrunt](#terragrunt).

Needs GNU Make 4.x, bash, curl, and podman or docker for the container based targets. `plan-md` needs jq.

## Update

```bash
make update-self
```

By default (`UPDATE_CHANNEL=release`) it downloads `terraform.Makefile` and `SHA256SUMS` from the latest GitHub release into a temp dir and checks the file against its line in `SHA256SUMS`. A missing `SHA256SUMS`, a missing line or a mismatch stops the update and leaves your file alone. Then it compares versions with `sort -V` and only replaces your copy when the download is newer.

`UPDATE_CHANNEL=master` takes the file from the master branch instead (`MAKE_REPOSITORY`), the 2.0.0 behaviour. There is no checksum for that, so it warns. `MAKE_RELEASE_URL` points the release channel somewhere else, for a fork or a `file://` directory when testing.

```mermaid
flowchart LR
    us([make update-self]) --> ch{UPDATE_CHANNEL}
    ch -- release --> dl["download terraform.Makefile<br/>and SHA256SUMS"]
    dl --> sum{"sha256sum -c<br/>matches?"}
    sum -- no, or SHA256SUMS missing --> stop["fail, file untouched"]
    sum -- yes --> ver{"newer?<br/>sort -V"}
    ch -- master --> raw["download from master<br/>no checksum, warns"]
    raw --> ver
    ver -- yes --> write["replace the Makefile<br/>(or the included file)"]
    ver -- no --> same["Already up to date"]

    classDef maint fill:#475569,stroke:#1E293B,color:#fff
    classDef ok fill:#059669,stroke:#064E3B,color:#fff
    classDef bad fill:#DC2626,stroke:#7F1D1D,color:#fff
    class us,ch,dl,sum,ver,raw maint
    class write,same ok
    class stop bad
```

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
    participant GH as GitHub release
    You->>Stub: make update-self
    Stub->>Lib: include, recipe runs with SELF = lib/terraform.mk
    Lib->>GH: curl terraform.Makefile and SHA256SUMS into a temp dir
    GH-->>Lib: latest release asset + checksums
    Lib->>Lib: checksum matches? not empty? has a MAKE_VERSION line?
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
    file --> md(["make plan-md<br/>Markdown for the PR"])
    md --> review
    review -- looks right --> apply([make apply])
    review -- needs work --> plan
    apply --> done["applied, tfplan deleted"]
    refresh(["make refresh<br/>apply -refresh-only"]) --> prompt{"binary asks<br/>yes/no"}
    nofile(["make apply<br/>without tfplan"]) --> prompt

    classDef core fill:#4F46E5,stroke:#312E81,color:#fff
    classDef planapply fill:#059669,stroke:#064E3B,color:#fff
    classDef neutral fill:#475569,stroke:#1E293B,color:#fff
    class init,fmt,validate core
    classDef inspect fill:#7C3AED,stroke:#4C1D95,color:#fff
    class plan,tplan,pdestroy,apply,refresh,nofile planapply
    class md inspect
    class file,review,done,prompt neutral
```

`make all` runs init, fmt, validate and plan. It stops there.

## Targets

```mermaid
flowchart LR
    mk["terraform/Makefile"]
    mk --> core["Core<br/>init · upgrade · migrate · reconfigure<br/>validate · fmt · fmt-check · test · version · req"]
    mk --> pa["Plan & Apply<br/>plan · apply · tplan · tapply<br/>plan-destroy · destroy · refresh · all · run-all"]
    mk --> state["State<br/>state · state-show · statepull · statepush · statebackup<br/>rmstate · rmstateall · mvstate · import<br/>taint · untaint · taintm · untaintm · taintfzf · untaintfzf · unlock"]
    mk --> secrets["Secrets (SOPS)<br/>sops-files · sops-check · sops-edit<br/>sops-encrypt · sops-decrypt"]
    mk --> ws["Workspaces<br/>ws · ws-select · ws-new"]
    mk --> inspect["Inspect<br/>output · show · plan-md · providers · info · console · graph"]
    mk --> qs["Quality & Security<br/>lint · trivy · tfsec · checkov · kics<br/>semgrep · megalint · scan · pre-commit"]
    mk --> docs["Docs & Visuals<br/>docs · rover · cost · infracost"]
    mk --> maint["Maintenance<br/>lock · clean · cache-clean · hook-install<br/>tfk8s · update-self · help"]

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
| `req` | Checks the binary (terraform >= 1.5, tofu >= 1.6; with terragrunt also the binary it wraps), the engine, and optional tools (terragrunt, jq, sops, ...) | `make req` |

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
| `run-all` | Terragrunt only: `terragrunt run --all -- CMD` in every unit below. `apply`/`destroy` need `CONFIRM=yes` | `make run-all plan` |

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
| `unlock` ⚠ | `force-unlock`; finds the lock ID itself when you give none (see [Stuck state locks](#stuck-state-locks)) | `make unlock` or `make unlock 1b2c3d4e-...` |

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
| `plan-md` | `tfplan` as Markdown: counts, address table, full plan in `<details>`. Stdout or `PLAN_MD=file` | `make plan-md PLAN_MD=plan.md` |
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
| `pre-commit` | Fast local gate: `fmt-check`, `validate` (after `init -backend=false`), `lint`, `trivy` | `make pre-commit` |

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
| `cache-clean` ⚠ | Removes the trivy cache volume (`TRIVY_CACHE_VOLUME`). `clean` never touches it | `make cache-clean` |
| `hook-install` | Writes `.git/hooks/pre-commit` that runs `make pre-commit` in this folder. Won't overwrite a hook without `CONFIRM=yes` | `make hook-install` |
| `tfk8s` | Converts `input.yaml` to `converted.tf` (needs tfk8s) | `make tfk8s` |
| `update-self` | Updates the Makefile from the latest release, checksum verified | `make update-self` |
| `help` | Lists the targets | `make` |

## Variables

Set them in the environment, in `.env` next to where you run make, or on the command line (`make plan TF_PARALLELISM=50`). `.env` is optional.

| Variable | Default | Notes |
| --- | --- | --- |
| `TF_BIN` | `terraform` if on PATH, else `tofu` | `terragrunt` works too. Terragrunt picks its binary from `TG_TF_PATH` (default `tofu`) |
| `TF_PLAN_FILE` | `tfplan` | Saved plan used by plan/apply/show |
| `TF_PARALLELISM` | `20` | |
| `TF_MORE_ARGS` | `-compact-warnings` | Passed to plan, apply, destroy and refresh |
| `TF_AUTO_APPROVE` | `false` | `true` adds `-auto-approve` to apply, tapply and destroy. CI only |
| `TF_LOCK_PLATFORMS` | `linux_amd64 linux_arm64 darwin_amd64 darwin_arm64 windows_amd64` | Used by `lock` |
| `CONFIRM` | empty | `yes` skips the confirmation prompts |
| `CLEAN_LOCK` | empty | `yes` makes `clean` delete `.terraform.lock.hcl` too |
| `PLAN_MD` | empty | File for `plan-md`; empty prints to stdout |
| `TRIVY_CACHE_VOLUME` | `xx-trivy-cache` | Named volume for trivy's DB, shared with the docker and helm files. Empty = no cache |
| `UPDATE_CHANNEL` | `release` | `release` (checksum verified) or `master` (no checksum) |
| `MAKE_RELEASE_URL` | `https://github.com/thereisnotime/xxMake/releases/latest/download` | Where `update-self` gets `terraform.Makefile` and `SHA256SUMS` |
| `MAKE_REPOSITORY` | raw `master/terraform/Makefile` | Used by `UPDATE_CHANNEL=master` |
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
plan.md
graph.svg
.infracost/
state-backups/
*.dec.*
.env
```

`SOPS_DECRYPT=auto` decrypts when it finds files, and only warns when sops is missing or a file can't be decrypted. `true` makes sops required and turns every failure into an error, including finding no encrypted files at all. `false` leaves sops out completely.

## Terragrunt

Set `TF_BIN=terragrunt` (in `.env` or the environment) and the Makefile drives a Terragrunt unit like a plain layer. Every command goes through `terragrunt run -- <command>`, the CLI of terragrunt 0.80 and later; older releases get the command directly (`terragrunt plan`). The plan file is passed as an absolute path, so units with `terraform { source = ... }`, which run in `.terragrunt-cache`, still write `tfplan` next to your `terragrunt.hcl`. Terragrunt itself picks `tofu` or `terraform` through `TG_TF_PATH`.

From the folder above the units, `run-all` runs one command in all of them, in dependency order:

```bash
make run-all plan
make run-all ARGS="plan -lock=false"           # flags go through ARGS
make run-all apply CONFIRM=yes                  # interactive per unit (--no-auto-approve)
make run-all apply CONFIRM=yes TF_AUTO_APPROVE=true   # CI
```

`apply` and `destroy` refuse to run without `CONFIRM=yes`. Terragrunt normally adds `-auto-approve` to every unit in `run --all`; the Makefile passes `--no-auto-approve` unless `TF_AUTO_APPROVE=true`, so each unit still shows its plan and asks. `run-all` does not decrypt SOPS files; with Terragrunt use `sops_decrypt_file()` in `terragrunt.hcl`.

```mermaid
flowchart LR
    root(["make run-all plan<br/>(stack root)"]) --> tg["terragrunt run --all<br/>-- plan"]
    tg --> net["network/<br/>terragrunt.hcl"]
    tg --> app["app/<br/>dependency: network"]
    net -. outputs .-> app
    unit(["make plan<br/>(in one unit)"]) --> one["terragrunt run --<br/>plan -out=/abs/tfplan"]
    confirm{"apply / destroy?"} -- "CONFIRM=yes" --> tg
    confirm -- "no CONFIRM" --> refuse["refused"]

    classDef planapply fill:#059669,stroke:#064E3B,color:#fff
    classDef neutral fill:#475569,stroke:#1E293B,color:#fff
    classDef qs fill:#DC2626,stroke:#7F1D1D,color:#fff
    class root,unit,tg,one planapply
    class net,app,confirm neutral
    class refuse qs
```

## Plan as Markdown

`make plan-md` turns the saved plan into Markdown for a pull request comment or a CI job summary:

```bash
make plan
make plan-md PLAN_MD=plan.md          # or: make plan-md >> "$GITHUB_STEP_SUMMARY"
```

The counts and the table of addresses come from `show -json`, using only the addresses and actions, never the values in the JSON. The full plan sits in a `<details>` block and comes from `show -no-color`, which prints `(sensitive value)` for everything marked sensitive, including variables loaded from SOPS files as long as the variable is declared `sensitive = true`.

```markdown
**terraform plan:** 3 to create, 0 to update, 0 to replace, 0 to delete

| Action | Address |
| --- | --- |
| create | `terraform_data.smoke` |
| create | `terraform_data.secret` |
| create | `module.echo.terraform_data.echo` |

<details><summary>Full plan</summary>
...
</details>
```

## Pre-commit

`make pre-commit` is the quick gate to run before committing: `fmt-check`, `validate` (after an `init -backend=false`, so no backend credentials are needed), `lint` (tflint) and `trivy`. Two ways to run it on every commit:

```bash
make hook-install                  # writes .git/hooks/pre-commit -> make -C <this dir> pre-commit
make hook-install CONFIRM=yes      # replace an existing hook
```

Or with the [pre-commit](https://pre-commit.com) framework, which runs `make pre-commit` against the Makefile in your repo:

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/thereisnotime/xxMake
    rev: v2.1.0
    hooks:
      - id: xxmake-terraform
        args: [-C, infra/app]      # folder with the Makefile
```

trivy keeps its vulnerability DB in the `TRIVY_CACHE_VOLUME` volume (`xx-trivy-cache`), so only the first run downloads it. `make cache-clean` removes the volume.

## Stuck state locks

`make unlock` without an ID runs a plan with `-lock-timeout=0s`, reads the lock ID from the error, and force-unlocks it after asking. With an ID it unlocks that one. CI checks this against a real stale lock: an apply that holds the lock on an http backend is killed with SIGKILL, then `make unlock CONFIRM=yes` has to clear it.

```mermaid
sequenceDiagram
    participant CI as crashed apply
    participant BE as state backend
    actor You
    participant Make as make unlock
    CI->>BE: LOCK (then killed)
    Note over BE: lock stays behind
    You->>Make: make unlock
    Make->>BE: plan -lock-timeout=0s
    BE-->>Make: locked, ID: 1b2c...
    Make->>You: Force-unlock 1b2c...? [y/N]
    You->>Make: y (or CONFIRM=yes)
    Make->>BE: force-unlock -force 1b2c...
    BE-->>Make: unlocked
```

Not every backend can do this. S3 (`use_lockfile`), GCS, azurerm, http and kubernetes keep the lock as an object, so it outlives the process and force-unlock removes it. The `pg` backend uses advisory locks that die with the database session: a stale pg lock can't exist, and force-unlock from another process is a no-op. Some backends also report the caller's lock info instead of the holder's; then pass the ID yourself.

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

From 2.0.0 to 2.1.0 nothing changes for existing targets. A 2.0.0 `make update-self` still pulls from master; after that, updates come from the releases with a checksum.
