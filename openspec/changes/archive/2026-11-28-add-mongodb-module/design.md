# Design

## Context

Greenfield module, v1.0.0, mirroring the architecture of `scaleway-rdb` (flat root module, resources named `this`, `for_each` maps keyed by stable keys, write-only ephemeral passwords, `checks.tf`, mock-provider tests, `examples/minimal` and `examples/complete`). Facts below were checked against the provider docs and source at tag v2.93.0 (latest, 2026-11-20); the provider docs omit `node_number` from the argument list although the schema requires it.

Constraints from the provider that shape the module:
- Managed MongoDB exists in `fr-par` only (Scaleway API).
- Without `private_network` and `public_network` the provider creates a public endpoint.
- `snapshot_id` conflicts with `version`, `user_name`, `password` and `password_wo`; it is `ForceNew`.
- `public_network` is Optional+Computed and the update path only handles `private_network`: the public endpoint is create-time.
- `volume_size_in_gb` must be a multiple of 5 and cannot decrease. `volume_type` defaults to `sbs_5k`.
- `node_type` ignores case in diffs; the provider truncates `x.y.z` versions to `x.y` only on change.
- `scaleway_mongodb_user`: `instance_id` and `name` are ForceNew; `password` xor `password_wo` is required.
- `scaleway_mongodb_snapshot`: `expires_at` required (provider schema), cannot be removed once set; `name` optional and computed.

## Goals / Non-Goals

**Goals:** a secure-by-default MongoDB instance (private first, TLS, write-only secrets, snapshots on), a small input contract, warnings for legal but risky choices, an empty second plan.

**Non-Goals:** databases/collections (MongoDB creates them on first write; roles name them), IP allow-lists (not offered by the provider), regions other than the provider's (only `fr-par` exists), creation of the private network, multi-instance modules, data sources (not needed; nothing is read).

## Decisions

### Provider evidence (v2.93.0 source, shallow clone of github.com/scaleway/terraform-provider-scaleway at the tag; S4)

- Implicit public endpoint: `internal/services/mongodb/instance.go`, create path: `if len(eps) == 0 { eps = append(eps, PublicNetwork{}) }`; the docs repeat it ("If neither private_network nor public_network is specified, a public network endpoint is created by default").
- `public_network` ignored after create: it is `Optional+Computed`, and the update function acts on `private_network` (delete and recreate endpoint), `version`, `volume_size_in_gb`, name, tags, schedule and the password; there is no code path creating or deleting a public endpoint on update.
- `password_wo`: `WriteOnly: true` at `instance.go:127` and `user.go:106`, with `RequiredWith: password_wo_version`; `password` is the only alternative and is `Sensitive` but stored in state, so the module never uses it.
- No ACL or allow-list: `grep -rniE 'acl|allow.?list|ip_filter' internal/services/mongodb` matches nothing; neither the instance schema nor the user schema offers any network restriction. The public endpoint is therefore protected by TLS and the password only.
- `tls_certificate` is read from the API certificate endpoint and is a public certificate.

### Resources and arguments (provider 2.93.0; first version in brackets)

| Resource | Arguments used | Introduced |
|---|---|---|
| `scaleway_mongodb_instance.this` | `name`, `version`, `node_type`, `node_number`, `volume_type`, `volume_size_in_gb`, `tags`, `region`, `project_id` | resource 2.47 (alpha), v1 API 2.58 |
| | `user_name`, `password_wo`, `password_wo_version` | `password_wo` 2.70 |
| | `snapshot_id` | 2.66 (snapshot action; restore 2.63 fix) |
| | `private_network { pn_id }` | 2.51 |
| | `public_network {}` | endpoints definition 2.55 |
| | `snapshot_schedule_frequency_hours`, `snapshot_schedule_retention_days`, `is_snapshot_schedule_enabled` | 2.60 |
| | `version` upgrade (blue/green) | 2.83 |
| | `settings` made computed (no perpetual diff) | 2.88 |
| `scaleway_mongodb_user.this` | `instance_id`, `name`, `password_wo`, `password_wo_version`, `roles { role, database_name, any_database }`, `region` | 2.60; `password_wo` 2.70 |
| `scaleway_mongodb_snapshot.this` | `instance_id`, `name`, `expires_at`, `region` | 2.66 |

Provider floor `~> 2.93` (`terraform-providers`: pessimistic constraint; `terraform-versioning`: a later floor raise is a major). The arguments set a lower bound of 2.88: `password_wo` on the instance and the user (2.70) is the newest argument the module sends, and 2.88 is the first version whose `settings` attribute is computed, without which the second plan is not empty. The floor is nevertheless 2.93, the latest release, because it is the version the integration fixture and `examples/complete` are applied on (`terraform-testing`, "Examples as tests") and a new module has no consumer locked on an older minor. The README compatibility table records it.

### Input contract (17 inputs)

The version input is `mongodb_version`: `version` is reserved for module blocks and `tofu validate` rejects it.

`name`, `node_type` required. `project_id`, `region`, `mongodb_version`, `restore_from_snapshot_id`, `node_number` (default 1), `volume` (`{type = "sbs_5k", size_in_gb = null}`), `admin_user` (`{name, password_version = 1}`), `admin_user_password` (sensitive, ephemeral), `private_network`, `public_endpoint` (false), `snapshot_schedule` (`{enabled = true, frequency_hours = 24, retention_days = 7}`), `tags` (list of `key=value`, validated, `distinct()` before sending), `users`, `user_passwords` (sensitive, ephemeral, same keys as `users`), `manual_snapshots`.

`private_network` is `object({ pn_id = string })`, default null, the shape of `scaleway-rdb` (cross-module consistency C1): adding an attribute later is non-breaking, whereas a string would become an object in a major release. `pn_id` accepts a bare UUID or `fr-par/uuid`; both read back unchanged because the provider suppresses the locality difference (`DiffSuppressFunc: dsf.Locality`, schema `pn_id`).

### Outputs (11)

`project_id`, `instance_id`, `instance_region`, `instance_version`, `instance_certificate` (not sensitive: it is the public certificate, `terraform-security` marks only secrets), `private_endpoint` (`ips`, `port`, `dns_records`), `public_endpoint` (`port`, `dns_record`), `connection_host`, `connection_port`, `users` (`id`, `name`), `manual_snapshots` (`id`, `name`). Endpoints use `try(..., null)` on the provider's list attributes. No password, no input echo (`terraform-outputs`).

### What lands in state

Instance: id, name, version, node type and number, volume, tags, endpoints (ids, IPs, ports, DNS names), `settings`, `tls_certificate` (public certificate, not a secret), `user_name`, `private_ip`. `password` stays null; `password_wo` is write-only and never stored; `password_wo_version` is stored. Users: id, name, roles, `password_wo_version`. Snapshots: id, name, size, node and volume type, timestamps. No credential is stored anywhere (`terraform-security`, `terraform-state`).

### Secure defaults

- No endpoint without a decision: `private_network == null && !public_endpoint` is rejected by a precondition on the instance (the provider would silently expose it).
- `public_endpoint` opt-in plus a `public_endpoint_enabled` check at every plan; TLS cannot be disabled and its certificate is exported.
- Passwords only through `*_wo` with `*_wo_version`; `ephemeral` + `sensitive` inputs, complexity validated (12-63 characters, four classes, per the console's documented rule, confirmed in Phase C; if the API accepts shorter passwords the bound is relaxed in a patch).
- Automated snapshots on by default (24 h / 7 days), `manual_snapshots[*].expires_at` mandatory so no snapshot is kept forever by accident.
- `node_number` is limited to 1 or 3 (the only values of the API).

### Validations, preconditions and checks (each has a scenario in the specs and a test)

Validations (variables): project_id UUID, tags `key=value`, name/node_type/user/snapshot name charset, region format, node_number in {1,3}, mongodb_version `^[0-9]+\.[0-9]+$`, volume.type, volume.size_in_gb, admin_user.name, password_version >= 1, admin password complexity, private_network.pn_id and restore_from_snapshot_id id format, snapshot_schedule >= 1, users: unique names, role set, exactly one role target, user password complexity, `user_passwords` keys subset of `users` keys, manual_snapshots expiry format.

Preconditions on `scaleway_mongodb_instance.this`: mongodb_version xor restore; `admin_user` and `admin_user_password` together; both null when restoring, set otherwise; endpoint decision (private network or `public_endpoint`). Precondition on `scaleway_mongodb_user.this`: every user has a password.

Checks (`checks.tf`, warnings only): `public_endpoint_enabled`, `public_endpoint_matches_instance` (compares the input with `length(scaleway_mongodb_instance.this.public_network)`, replaces a failure or perpetual diff by an explicit message because the provider ignores later changes; when the input is false and the instance is public it says the instance is STILL PUBLIC and must be replaced), `snapshot_schedule_disabled`, `manual_snapshot_expired`, `users_any_database_privileged` (db_admin or read_write on `any_database = true`) (`timecmp(expires_at, plantimestamp()) <= 0`, known at plan time unlike `timestamp()`; an expired snapshot is deleted by the service and recreated by the provider at each apply).

### Ordering of users and snapshots

The first real run showed the API refuses user creation while the instance is in the transient state `snapshotting`, which a manual snapshot causes. `scaleway_mongodb_snapshot.this` therefore has `depends_on = [scaleway_mongodb_user.this]`: users first, snapshots after.

### Saved plan files

The SDKv2 shim of the Scaleway provider can store write-only values in the private data of a saved plan file. The integration run unpacks the plan file (a zip: every member is searched with `zipfile`, never grepped raw) and requires the passwords to be absent; for this module they were. SECURITY.md and TESTING.md state that plan files must be treated as secrets in any case.

### Perpetual diff avoidance

- `snapshot_schedule` always sends enabled, frequency and retention, matching the server's read-back; no reliance on Computed.
- `volume.type` defaults to the provider default `sbs_5k`; `size_in_gb = null` keeps the provider's computed size.
- `version` is validated as `major.minor`, the form of the API schema; if the read-back returns a patch version the real test shows a non-empty second plan and the fallback is documented below.
- `node_type` case differences are suppressed by the provider.
- `public_network` is only emitted when requested and never removed by the provider; the check, not a diff, reports drift.
- Tags go through `distinct()` to keep the list stable.
- Write-only passwords never diff; a new value needs a new version.

### State migration

None: first release. Later renames require `moved` blocks (`terraform-versioning`). Changing a `users` or `manual_snapshots` key recreates the object, documented in the README.

### Restore from snapshot

`restore_from_snapshot_id` is passed as `snapshot_id`; `version`, `user_name` and passwords are not sent (provider conflicts). The restored instance keeps the snapshot's data, users and passwords (credentials valid on the source stay valid; documented in SECURITY.md and the README). The volume size defaults to the snapshot's; setting a smaller `volume.size_in_gb` fails on the server. Verified in Phase C by the restore step of the fixture.

### Deviations

None.

### Tests and CI (terraform-testing, terraform-repo-gitlab-ci)

- **Unit suite** `tests/main.tftest.hcl`: mock provider, no account, `command = plan` except the output runs (`apply` on the mock). The STILL PUBLIC warning of `public_endpoint_matches_instance` cannot be reproduced on the mock provider, which recomputes the public endpoint block from the configuration; `run.sh` proves it on the real provider (plan with `public_endpoint = false` on a public instance). Run by `mise run test` (`tofu test`) and by CI: in the GitLab job `validate:opentofu` (matrix: minimum supported OpenTofu and the `mise.toml` pin, as in `gitlab-management`), in the GitHub `ci.yml` job `validate-opentofu` and in `release.yml`; `create:release` lists the jobs in `needs:`.
- **Integration fixture** `tests/integration/`: `main.tf` (`source = "../.."`), `providers.tf` (the only `provider` block besides the examples, credentials from the environment), `ping.js` and `run.sh` (`set -euo pipefail`, `trap cleanup EXIT INT TERM` that always destroys). Modes: `owner` (`SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `SCW_DEFAULT_PROJECT_ID`) and `least` (`SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`; prints `SKIPPED` when unset; no IAM key is ever created by the suite). The permission sets of the least run were verified live with `scw iam permission-set list`: `MongoDBFullAccess` and `PrivateNetworksFullAccess` scoped to the sandbox project, listed in `SECURITY.md`. Every run has the unique name prefix `tfmod-mongodb-it-<CI_PIPELINE_ID or epoch>`. Per mode: plan; apply; secret-not-in-state/plan proof (S1: the two random passwords, at least 24 characters, passed by `TF_VAR_*`, are searched with `grep -qF -f <(printf '%s' "$secret")` in `tofu show -json <planfile>`, in the unzipped plan file and in `tofu state pull`; output is never printed and `set -x` is off); `scw` JSON assertions; `plan -detailed-exitcode` == 0; destroy; leftover listing by prefix, which only lists (a failed destroy fails the run, keeps the state directory and prints the listing). The mongosh ping is `mongosh --nodb --file ping.js`; the script reads host, user, password and CA from `process.env` (S5). The fixture is the lean server-asserting scenario; `examples/complete` carries the full surface.
- **Fixture scenario (owner)**: private network, 1-node `MGDB-PLAY2-NANO` instance on `sbs_5k` 5 GB with a public endpoint (TLS handshake check), one user with a role, one manual snapshot expiring in 1 day, default schedule. Assertions: instance `ready`, version, node type and number, schedule 24/7 enabled, tags, private and public endpoints, user listed with its role, snapshot listed with its expiry, TLS handshake with `openssl s_client`, an authenticated ping with `mongosh --nodb --file ping.js` if `mongosh` is installed (pinned as `npm:mongosh` in `mise.toml`; otherwise skipped with a message). **Public exposure window**: the fixture instance has a public endpoint from creation until destroy (about 15-25 minutes, longer with the restore step); there is no IP allow-list, so it is protected by TLS and a random password of at least 24 characters on an empty database; `TESTING.md` records this. **Restore step** (approved): after the empty second plan the fixture adds a second module call (`restore_snapshot_id` variable, `count = 0` by default) restoring from the manual snapshot, waits for `ready`, asserts version and node type of the restored instance, requires an empty plan, then destroys both instances and the snapshot.
- **CI**: the kit follows `terraform-repo-gitlab-ci` (A7): `validate:opentofu` (matrix of the minimum OpenTofu and the `mise.toml` pin, `tofu test` included), `validate:terraform`, `validate:examples`, `validate:tflint`, `security:trivy` (`trivy config` and `trivy fs`, `.trivyignore.yaml`, trivy pinned in `mise.toml`), `validate:specs`, `pre-commit`, `verify:changelog`, all in `create:release` `needs:`; the GitHub `ci.yml` and `release.yml` mirror them. The kit files (`.gitlab/*.yml`, `mise.toml`, `.pre-commit-config.yaml`, `.tflint.hcl`, `.trivyignore.yaml`, `.gitleaks.toml`, `.terraform-docs.yml`) are aligned on `gitlab-management`, the up-to-date reference.
- **CI job** `test:integration:scaleway` in `.gitlab/integration.yml` (included from `.gitlab-ci.yml`): `when: never` unless `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` are set (protected, masked CI variables, created by the maintainers, not by this change); runs on release tags, schedules and changes to `*.tf` or `tests/`; `resource_group: scaleway-sandbox`; OpenTofu installed with checksum verification; listed in `create:release` `needs:`. `mise run test-integration` runs the same script locally.
- **Examples**: each example keeps its `provider` block in `providers.tf` (`terraform-providers`), never in `main.tf`.
- **README compatibility table**: one row per module version: OpenTofu and Terraform versions used for validate and unit tests, provider version, which scenarios were applied (fixture `owner`, `least`, restore, `examples/complete`) and the date; Phase C fills it.
- `TESTING.md` documents the unit suite, the integration suite, its sandbox, its environment variables and its costs, structured like the one of `gitlab-management`.

## Risks / Trade-offs

- **Version read-back**: if the API returns `7.0.x`, `version = "7.0"` produces a diff. Mitigation: Phase C catches it; fallback is to accept patch versions in validation and document that the module cannot upgrade by minor change automatically.
- **Public endpoint immutability**: documented limit of the provider; a check warns; recreating requires `-replace`.
- **Blue/green upgrade** changes the instance id; dependent users need a second apply (provider note); documented.
- **Password policy** (12-63) comes from the console text, not the API schema; Phase C confirms.
- **`for_each` key renames** recreate users/snapshots; documented.
- Single node default gives no redundancy (README states 3 nodes for production); chosen for the cheapest smoke test and because 3 nodes triple the cost.
- Provider 2.93 floor excludes consumers locked on older minors; acceptable for a v1.0.0 release.

## Real-account test plan (Phase C, region fr-par, needs user approval of the cost)

Prefix `tfmod-mongodb-it-<epoch>`, tag `purpose=module-test`, smallest sizes only (`MGDB-PLAY2-NANO`, 1 node, 5 GB). Credentials from `mise.local.toml` (never printed). Everything is destroyed on exit, also on failure.
1. `MODE=owner tests/integration/run.sh` (also `mise run test-integration`): the lean scenario above, then the restore step. Two instance lifetimes (original and restored). `least` prints `SKIPPED` unless the least-privilege key is provided.
2. `examples/complete`: `tofu apply`, `tofu plan -detailed-exitcode` exit 0, `tofu destroy`, `scw` listing shows zero leftovers. The full surface (public and private endpoints, two users with roles, schedule, tags, manual snapshot, every input once).
3. Fill the README compatibility table with versions and date.
Estimate (to confirm on the Scaleway price list before approval): instance and volume are billed hourly, roughly 0.02-0.05 EUR per hour per instance. Duration about 60-80 minutes for the fixture (creation, snapshot and restore take 5-15 minutes each) and 30-40 minutes for `examples/complete`; total under 1 EUR including the restore.
