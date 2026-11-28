# Proposal

## Why

Teams that need a managed MongoDB on Scaleway have no module in the `scaleway-*` family (`scaleway-rdb` covers PostgreSQL/MySQL only). The provider resources exist (`scaleway_mongodb_instance`, `scaleway_mongodb_user`, `scaleway_mongodb_snapshot`) but their defaults are unsafe for production: without a `private_network` and a `public_network` block the instance is exposed publicly, passwords default to the state-stored `password` argument, and `expires_at` on snapshots is easy to forget. This module encodes the secure choices once.

## What Changes

First release, semver **major** initial: **v1.0.0** (`terraform-versioning`). Nothing is renamed or removed because nothing exists yet.

- One `scaleway_mongodb_instance` with `mongodb_version` (the name `version` is reserved for module blocks), node type, node count (1 or 3), volume type and size, tags, region and project.
- Admin user with a write-only password (`admin_user` + ephemeral `admin_user_password`, `password_wo` + `password_wo_version`); no `password` argument is ever used.
- Private network by default: the module refuses to plan without `private_network = { pn_id = ... }` unless `public_endpoint = true` is set explicitly, because the provider silently creates a public endpoint otherwise. TLS is always on (provider exposes the certificate).
- Automated snapshot schedule on by default (every 24 h, kept 7 days), configurable through `snapshot_schedule`.
- Optional restore from a snapshot (`restore_from_snapshot_id`).
- Additional users (`scaleway_mongodb_user`) keyed by a stable map key, write-only passwords in an ephemeral `user_passwords` map keyed like `users`, roles per database or on any database.
- Manual snapshots (`scaleway_mongodb_snapshot`) keyed by a stable map key, with a mandatory `expires_at`.
- Plan-time guards (validations, preconditions, checks), unit tests with a mock provider, `examples/minimal` and `examples/complete`, README with terraform-docs and a compatibility table, `TESTING.md`, an integration fixture (`tests/integration/run.sh`, owner and least-privilege modes, restore-from-snapshot step) with the CI job `test:integration:scaleway`, the `tofu test` step in CI, and a real-account run of the fixture and of `examples/complete` before release.
- No input or output changes types/defaults of an earlier release: all are new.

**What lands in state:** instance attributes (id, name, version, node type/number, volume, tags, endpoints with IPs/ports/DNS names, settings, public TLS certificate, `user_name`), user ids/names/roles, snapshot metadata. Never any password: `password` stays `null`, `password_wo*` are write-only (`terraform-security`: write-only argument plus `*_wo_version`; no exception needed).

## Capabilities

### New Capabilities
- `module-contract`: supported OpenTofu/Terraform and provider versions, no provider/backend block, input and output contract, defaults, types, write-only/ephemeral password handling, password and identifier validation.
- `instance`: the MongoDB instance: version, node type and number, volume, admin user, tags, region/project, snapshot schedule, restore from snapshot, TLS certificate and endpoint outputs.
- `users`: additional users, their roles per database, and their write-only passwords.
- `snapshots`: manual snapshots with mandatory expiry and their expiry warning.
- `network-access`: private network attachment, public endpoint opt-in, and the guards around them.

### Modified Capabilities
<!-- none: openspec/specs/ is empty -->

## Impact

- New files: `versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `checks.tf`, `tests/main.tftest.hcl`, `examples/{minimal,complete}`, README; repository kit and OpenSpec setup already added in this branch.
- Consumers: none yet. Pin `?ref=v1.0.0`. Provider floor `~> 2.93`, `required_version >= 1.11.0`.
- Cost of the real-account test (Phase C): see design.md, "Real-account test plan".
- Standards applied: `quality-simplicity`, `quality-security`, `quality-production-readiness`, `quality-efficiency`, `terraform-providers`, `terraform-versioning`, `terraform-security`, `terraform-state`, `terraform-testing`, `terraform-variables`, `terraform-outputs`, `terraform-module-structure`.
