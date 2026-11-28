# Tasks

## 1. Module code (versions.tf, variables.tf, main.tf, outputs.tf, checks.tf)

- [x] 1.1 Fetch `terraform-code-style`, `terraform-variables`, `terraform-outputs`, `terraform-module-structure`, `terraform-naming` before editing HCL
- [x] 1.2 `versions.tf`: `required_version >= 1.11.0`, provider `scaleway/scaleway ~> 2.93`
- [x] 1.3 `variables.tf`: the 17 inputs of the module-contract spec, grouped by theme, with `description` and `type` on each, `sensitive` + `ephemeral` on the two password inputs, and every validation of the specs with its exact error message
- [x] 1.4 `main.tf`: `scaleway_mongodb_instance.this` (write-only admin password, dynamic `private_network` and `public_network`, `snapshot_id` restore, schedule, `distinct(tags)`) with the four preconditions of design.md; `scaleway_mongodb_user.this` (`for_each = var.users`, `password_wo`, dynamic-free `roles`, password precondition); `scaleway_mongodb_snapshot.this` (`for_each = var.manual_snapshots`)
- [x] 1.5 `outputs.tf`: the 11 outputs with `description`, `try(..., null)` endpoints, `instance_certificate` not sensitive
- [x] 1.6 `checks.tf`: `public_endpoint_enabled`, `public_endpoint_matches_instance` (STILL PUBLIC wording), `snapshot_schedule_disabled`, `manual_snapshot_expired`, `users_any_database_privileged`
- [x] 1.7 Create `locals.tf` only if an expression repeats; no `data.tf`, no `provider {}`, no `backend {}`

## 2. Unit tests (tests/main.tftest.hcl, mock provider)

- [x] 2.1 Happy paths: minimal private instance, public-only, private plus public, defaults (schedule 24/7, `sbs_5k`), write-only admin password (`password_wo_version`, `password == null`), restore from snapshot (no `version`, `user_name`, `password_wo`), users with roles and write-only passwords, manual snapshots, `distinct` tags
- [x] 2.2 One `expect_failures` run per validation of the specs (project_id, tags, name, node_type, region, node_number, mongodb_version, volume.type, volume.size_in_gb, admin_user.name, password_version, admin password, private_network.pn_id, restore_from_snapshot_id, schedule, user name uniqueness/charset, role value, role target none/both, user password, unknown `user_passwords` key, snapshot expiry format and name)
- [x] 2.3 One run per precondition (mongodb_version xor restore, admin user/password pairing, admin with restore, admin required without restore, no endpoint, missing user password)
- [x] 2.4 One run per check (`public_endpoint_enabled`, `public_endpoint_matches_instance`, `snapshot_schedule_disabled`, `manual_snapshot_expired`, `users_any_database_privileged`), warning and no-warning cases

## 3. Examples

- [x] 3.1 `examples/minimal`: `versions.tf`, `providers.tf` (the `provider` block, `terraform-providers`), `main.tf`, `outputs.tf`; private network, one instance, ephemeral password variable
- [x] 3.2 `examples/complete`: `versions.tf`, `providers.tf`, `main.tf`, `outputs.tf`; private network plus public endpoint, 3-node-ready variables, `sbs_15k` option commented, two users with roles, schedule, tags, manual snapshot, every input used once; names prefixed `tfmod-mongodb-it`, tag `purpose=module-test`; local state gitignored

## 3b. Integration fixture, test tasks and CI (terraform-testing, terraform-repo-gitlab-ci)

- [x] 3b.1 `tests/integration/main.tf` (`source = "../.."`, `restore_snapshot_id` variable with a second module call `count = 0` by default, names with prefix `tfmod-mongodb-it`, tag `purpose=module-test`) and `tests/integration/providers.tf` (credentials from the environment)
- [x] 3b.2 `tests/integration/run.sh` and `ping.js` (`set -euo pipefail`, `trap cleanup EXIT INT TERM`, unique prefix `tfmod-mongodb-it-<pipeline or epoch>`, random passwords of 24+ characters through `TF_VAR_*`, sentinel search in plan JSON, plan file and state pull, leftover listing only, state kept when the destroy fails): modes `owner` and `least` (`SKIPPED` message when `SCW_ACCESS_KEY_LEAST`/`SCW_SECRET_KEY_LEAST` are unset), password sentinel absent from plan and `tofu show`, apply, `scw` JSON assertions (instance ready, version, node type and number, schedule, tags, endpoints, user and role, snapshot and expiry), TLS handshake (and `mongosh --nodb --file ping.js` reading `process.env`, when installed), `plan -detailed-exitcode` == 0, restore step with its own assertions and empty plan, destroy, zero leftovers by prefix with `scw`; no secret in any argument list
- [x] 3b.3 `mise.toml`: tasks `test` (`tofu test`) and `test-integration` (owner, then least when its variables are set), as in `gitlab-management`
- [x] 3b.4 `.gitlab/integration.yml` with job `test:integration:scaleway` (`when: never` unless the three `SCW_*` variables are set, tags, schedules and test-related changes, `resource_group: scaleway-sandbox`, OpenTofu download with SHA256 verification, `TOFU_VERSION` in `.gitlab/global.yml` equal to the `mise.toml` pin); include it from `.gitlab-ci.yml`; do not create the CI variables
- [x] 3b.5 Kit aligned on `gitlab-management` (A7): `.gitlab/{global,pre-commit,release,specs}.yml`, `mise.toml` (trivy, checkov, osv-scanner, gitleaks, mongosh pins), `.pre-commit-config.yaml` (validate, checkov, trivy, gitleaks), `.tflint.hcl`, `.trivyignore.yaml`, `.gitleaks.toml`, `.terraform-docs.yml`, `.gitattributes`; every trivy finding fixed or justified in `.trivyignore.yaml`. CI unit suite: add `tofu test` to `validate:opentofu` in `.gitlab/release.yml` (matrix of minimum supported and pinned OpenTofu), add `validate:examples` per `terraform-repo-gitlab-ci`, list the test and integration jobs in `create:release` `needs:`; add `tofu test` to the GitHub `ci.yml` (`validate-opentofu`) and to `release.yml`, and list it in the release `needs:`
- [x] 3b.6 `SECURITY.md` rewritten for this module (what lands in state, network exposure, no IP allow-list on the public endpoint and TLS always on, what `restore_from_snapshot_id` and snapshots imply (restored instance keeps the source users and passwords; snapshot data outlives the instance until `expires_at`), least-privilege permission sets `MongoDBFullAccess` and `PrivateNetworksFullAccess` on the sandbox project, rotation of the sandbox keys); the rdb text of the kit is removed
- [x] 3b.7 `TESTING.md`: unit suite, integration suite (modes, variables, sandbox, running locally), costs, and the public exposure window of the fixture; structured like the one of `gitlab-management`

## 4. Documentation

- [x] 4.1 `README.md` structured like `scaleway-rdb` (badges, features, quick start, input reference by input, upgrade/blue-green note, security features, what lands in state, supported regions, compatibility table, contributing), terraform-docs block between `BEGIN_TF_DOCS` and `END_TF_DOCS` generated, never edited by hand
- [x] 4.2 README has a Compatibility table (module version, OpenTofu/Terraform for validate and unit tests, provider, scenarios applied, date) as in `gitlab-management`, and states the single-node default, the creation-time public endpoint, the stable-key rule for `users` and `manual_snapshots`, and the password policy

## 5. Verification (report outputs as-is)

- [x] 5.1 `tofu fmt -recursive`
- [x] 5.2 `tofu init -backend=false && tofu validate` on the module and each example
- [x] 5.3 `terraform init -backend=false && terraform validate` on the module and each example
- [x] 5.4 `tflint --recursive`
- [x] 5.5 `tofu test`
- [x] 5.6 `pre-commit run -a` (terraform-docs README regeneration)
- [x] 5.7 `mise run spec-validate`
- [x] 5.8 `bash -n` and `shellcheck` on `tests/integration/run.sh` and `scripts/*.sh`; `trivy config .` and `trivy fs .`; the integration suite itself runs only in Phase C

## 6. Real-account test (Phase C, only after the user approves the cost)

- [x] 6.1 `MODE=owner tests/integration/run.sh` (or `mise run test-integration`) with the credentials of `mise.local.toml` (never printed): apply, assertions, empty second plan, restore from the manual snapshot with its assertions and empty plan, destroy, zero leftovers; `least` reports `SKIPPED` unless its keys are provided
- [x] 6.2 `examples/complete`: `tofu apply`, `tofu plan -detailed-exitcode` exits 0, `tofu destroy` always (also after a failure), `scw` listing of instances, snapshots and private networks shows zero leftovers on the prefix `tfmod-mongodb-it`
- [x] 6.3 If a second plan is not empty (version read-back, schedule), fix the cause before continuing; confirm the password policy accepted by the API and the least-privilege permission sets if the `least` keys exist
- [x] 6.4 Fill the README compatibility table: versions of OpenTofu, Terraform and provider, scenarios applied, date

## 7. Release

- [x] 7.1 Commit subject reads as the `CHANGELOG.md` line: `Create a Scaleway MongoDB instance with write-only passwords, users, manual snapshots, restore and a private network or opt-in public endpoint`; no breaking-change notes (first release)
- [x] 7.2 Archive the change with `/openspec-archive-change` (done); the release script runs `mise run changelog` and tags `v1.0.0`
