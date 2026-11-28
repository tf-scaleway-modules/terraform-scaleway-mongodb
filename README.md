<p align="center">
  <img src="https://raw.githubusercontent.com/tf-scaleway-modules/.github/main/profile/assets/modules/tf-scaleway-mongodb-logo.png" alt="TF Scaleway MongoDB" width="600">
</p>

# Scaleway MongoDB Terraform Module

[![License: Apache 2.0][apache-shield]][apache]
[![OpenTofu | Terraform >= 1.11][terraform-badge]][terraform-url]
[![Scaleway provider ~> 2.93][scaleway-badge]][scaleway-url]
[![Latest release][release-badge]][release-url]
[![Pipeline status][pipeline-badge]][pipeline-url]
[![GitHub mirror][github-badge]][github-url]

A **production-ready** Terraform/OpenTofu module for one Scaleway Managed MongoDB instance: private network by default, public endpoint as an explicit opt-in, write-only ephemeral passwords, automated snapshots on by default, additional users with per-database roles, and manual snapshots with a mandatory expiry.

## Features

- **Private first**: the module refuses to plan without a private network unless `public_endpoint = true` is set on purpose, because the provider would otherwise expose the instance publicly.
- **Secrets stay out of the state and the plan**: admin and user passwords are ephemeral inputs sent through the write-only `password_wo` argument with a version for rotation.
- **TLS always on**: the certificate of the instance is an output.
- **Snapshots**: automated schedule on by default (every 24 hours, kept 7 days), manual snapshots with a mandatory `expires_at`, and restore of a new instance from a snapshot.
- **Users and roles**: additional users keyed by a stable map key, roles per database or on any database.
- **Guardrails**: validation of every input, preconditions, and plan-time warnings (public endpoint, still-public instance, disabled schedule, expired snapshot, broad roles).

## Quick Start

### Prerequisites

- OpenTofu >= 1.11.0 or Terraform >= 1.11.0
- A Scaleway account with API credentials configured (Managed MongoDB is available in `fr-par`)
- Scaleway provider `~> 2.93`

### Basic usage

```hcl
module "mongodb" {
  source = "git::https://gitlab.com/leminnov/terraform/modules/scaleway-mongodb.git?ref=v1.0.0"

  name            = "my-mongodb"
  node_type       = "MGDB-PLAY2-NANO"
  mongodb_version = "8.0"

  admin_user          = { name = "admin" }
  admin_user_password = var.admin_password # ephemeral variable, never stored in state

  private_network = { pn_id = scaleway_vpc_private_network.this.id }

  users = {
    app = {
      name  = "app"
      roles = [{ role = "read_write", database_name = "app" }]
    }
  }
  user_passwords = {
    app = var.app_password # ephemeral variable, same key as users
  }

  manual_snapshots = {
    before_upgrade = { name = "before-upgrade", expires_at = "2027-06-30T00:00:00Z" }
  }
}
```

### Restore from a snapshot

```hcl
module "mongodb_restored" {
  source = "git::https://gitlab.com/leminnov/terraform/modules/scaleway-mongodb.git?ref=v1.0.0"

  name                     = "my-mongodb-restored"
  node_type                = "MGDB-PLAY2-NANO"
  restore_from_snapshot_id = module.mongodb.manual_snapshots["before_upgrade"].id
  private_network          = { pn_id = scaleway_vpc_private_network.this.id }
}
```

A restored instance keeps the data, the users and the passwords of the snapshot: `admin_user`, `admin_user_password` and `mongodb_version` must be null, and the credentials valid on the source instance are valid on the restored one.

### Connecting

`connection_host` (and the DNS names of `private_endpoint` and `public_endpoint`) has **SRV and TXT records, no A record**: connect with a `mongodb+srv://` string, for example `mongodb+srv://user:password@<connection_host>/?tls=true&authSource=admin`, and verify TLS with `instance_certificate`. The certificate is a self-signed certificate of the instance without subject alternative name, so give it to the driver as the CA file (`tlsCAFile`); a driver that insists on host-name verification needs `tlsAllowInvalidHostnames`. Never put the password in a command line.

### Upgrading the MongoDB version

Raise `mongodb_version` (for example `7.0` to `8.0`). The provider performs a blue/green upgrade, which may give the instance a new ID. Users and snapshots reference the instance ID, so a second `apply` may be needed to reconcile them; the plan after it is empty.

## Input reference

| Input | Notes |
|-------|-------|
| `name`, `node_type` | Required. `node_type` is case-insensitive for the provider (`scw mongodb node-type list`). |
| `mongodb_version` | `major.minor` such as `8.0` (`scw mongodb version list`). The name `version` is reserved for module blocks. Exactly one of it and `restore_from_snapshot_id`. |
| `node_number` | `1` (standalone, the default, no redundancy) or `3` (replica set, recommended for production). |
| `volume` | `type` `sbs_5k` or `sbs_15k`; `size_in_gb` a multiple of 5, can only grow. |
| `admin_user`, `admin_user_password` | Required together unless restoring. 12 to 63 characters with an uppercase letter, a lowercase letter, a digit and a special character. Raise `admin_user.password_version` to rotate. |
| `private_network` | `{ pn_id = "<uuid>" }`, optionally `fr-par/<uuid>`. |
| `public_endpoint` | Default `false`. **MongoDB offers no IP allow-list**: the public endpoint is protected by TLS and the password only. The provider applies it at creation only. |
| `snapshot_schedule` | `{ enabled = true, frequency_hours = 24, retention_days = 7 }`. |
| `users`, `user_passwords` | Keyed by a stable reference; renaming a key recreates the user. Roles: `read`, `read_write`, `db_admin`, `sync`, each on one `database_name` or `any_database = true`. |
| `manual_snapshots` | Keyed by a stable reference; `expires_at` mandatory, UTC RFC 3339 (`2027-06-30T00:00:00Z`) and **at most one year ahead** (the API refuses a later date; the plan fails first). Snapshots outlive the instance until they expire. |
| `tags` | `key=value` strings without whitespace. |
| `project_id`, `region` | `null` uses the provider default. |

### The public endpoint cannot be changed after creation

The provider ignores a later change of the public endpoint. If you set `public_endpoint = false` on an instance created public, **the instance is STILL PUBLIC**; the check `public_endpoint_matches_instance` says so on every plan. To close the endpoint, replace the instance (`tofu apply -replace=module.<name>.scaleway_mongodb_instance.this`), after taking a snapshot. Setting `public_endpoint = true` on a private instance does not add a public endpoint either.

## Examples

- [`examples/minimal`](examples/minimal): one standalone instance on a private network.
- [`examples/complete`](examples/complete): both endpoints, users with roles, schedule, tags and a manual snapshot.

## Security Features

- Passwords reach the provider only through `password_wo`; no password lands in the state or the plan file.
- TLS is always enabled; `instance_certificate` is the public certificate to verify the connection.
- No endpoint without an explicit decision; a warning at every plan while the endpoint is public.
- See [SECURITY.md](SECURITY.md) for what lands in state, the snapshot and restore implications and the least-privilege permission sets.

## Compatibility

| Module | OpenTofu | Terraform | Provider | Scenarios applied |
|--------|----------|-----------|----------|-------------------|
| 1.0.0 | 1.13.10 (validate, unit tests, integration) | 1.17.2 (validate) | 2.93.0 | 2026-11-28, fr-par, `MGDB-PLAY2-NANO` 1 node: integration fixture `owner` (apply in about 7 min, empty second plan, user and snapshot assertions, TLS handshake and authenticated `mongodb+srv` ping, STILL PUBLIC warning, restore from the manual snapshot with empty plan, destroy, nothing left) and `examples/complete` (apply, empty second plan, destroy); `least` not run (no least-privilege key); 3-node replica set, `sbs_15k` and version upgrade untested |

## Supported regions

Managed MongoDB is available in `fr-par` only.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_scaleway"></a> [scaleway](#requirement\_scaleway) | ~> 2.93 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_scaleway"></a> [scaleway](#provider\_scaleway) | ~> 2.93 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [scaleway_mongodb_instance.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/mongodb_instance) | resource |
| [scaleway_mongodb_snapshot.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/mongodb_snapshot) | resource |
| [scaleway_mongodb_user.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/mongodb_user) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_admin_user"></a> [admin\_user](#input\_admin\_user) | Initial admin user: `name` and `password_version` (default 1, increment it with a new `admin_user_password` to rotate). Required unless `restore_from_snapshot_id` is set, and then it must be null; must be set together with `admin_user_password`. | <pre>object({<br/>    name             = string<br/>    password_version = optional(number, 1)<br/>  })</pre> | `null` | no |
| <a name="input_admin_user_password"></a> [admin\_user\_password](#input\_admin\_user\_password) | Password of the initial admin user, sent through the write-only `password_wo` argument so it never lands in the state or the plan (OpenTofu/Terraform 1.11 or later). Provide it from an ephemeral source or `TF_VAR_admin_user_password`; bump `admin_user.password_version` to apply a new value. 12 to 63 characters with an uppercase letter, a lowercase letter, a digit and a special character. | `string` | `null` | no |
| <a name="input_manual_snapshots"></a> [manual\_snapshots](#input\_manual\_snapshots) | Map of manual snapshots, keyed by a stable reference used for resource addressing (renaming a key recreates the snapshot). `expires_at` is mandatory, in UTC RFC 3339 (`2027-06-30T00:00:00Z`) and at most one year ahead; `name` is generated when null. Snapshots outlive the instance until they expire. | <pre>map(object({<br/>    name       = optional(string)<br/>    expires_at = string<br/>  }))</pre> | `{}` | no |
| <a name="input_mongodb_version"></a> [mongodb\_version](#input\_mongodb\_version) | MongoDB version as `major.minor`, for example `8.0` (list them with `scw mongodb version list`). Raising it upgrades the instance, possibly with a new instance ID (blue/green); users may then need a second apply. Exactly one of `mongodb_version` and `restore_from_snapshot_id` must be set; a restored instance takes the version of the snapshot. | `string` | `null` | no |
| <a name="input_name"></a> [name](#input\_name) | Name of the MongoDB instance. | `string` | n/a | yes |
| <a name="input_node_number"></a> [node\_number](#input\_node\_number) | Number of nodes: `1` (standalone, no redundancy) or `3` (replica set with high availability, recommended for production). | `number` | `1` | no |
| <a name="input_node_type"></a> [node\_type](#input\_node\_type) | Node type of the instance, for example `MGDB-PLAY2-NANO` (list them with `scw mongodb node-type list`). Case is ignored by the provider. | `string` | n/a | yes |
| <a name="input_private_network"></a> [private\_network](#input\_private\_network) | Private Network of the instance: `pn_id` is its UUID, optionally prefixed by the region (`fr-par/<uuid>`). `null` means no private endpoint, which requires `public_endpoint = true`. | <pre>object({<br/>    pn_id = string<br/>  })</pre> | `null` | no |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | Scaleway Project ID (UUID) in which the instance is created. `null` uses the default project of the provider configuration; the project actually used is exposed by the `project_id` output. | `string` | `null` | no |
| <a name="input_public_endpoint"></a> [public\_endpoint](#input\_public\_endpoint) | Exposes the instance on a public endpoint, alone or next to the private one. MongoDB offers no IP allow-list: the endpoint is protected by TLS and the password only. The provider applies it at creation only; changing it later does not change the instance (see the `public_endpoint_matches_instance` check). | `bool` | `false` | no |
| <a name="input_region"></a> [region](#input\_region) | Region of the instance, for example `fr-par` (the only region where Managed MongoDB is available). `null` uses the region of the provider configuration. | `string` | `null` | no |
| <a name="input_restore_from_snapshot_id"></a> [restore\_from\_snapshot\_id](#input\_restore\_from\_snapshot\_id) | ID of a MongoDB snapshot (UUID, optionally prefixed by the region, `fr-par/<uuid>`) from which the instance is created; changing it replaces the instance. The restored instance keeps the data, users and passwords of the snapshot, so `admin_user`, `admin_user_password` and `mongodb_version` must be null. | `string` | `null` | no |
| <a name="input_snapshot_schedule"></a> [snapshot\_schedule](#input\_snapshot\_schedule) | Automated snapshots: `enabled` (default true), `frequency_hours` (default 24) and `retention_days` (default 7), both whole numbers of 1 or more. | <pre>object({<br/>    enabled         = optional(bool, true)<br/>    frequency_hours = optional(number, 24)<br/>    retention_days  = optional(number, 7)<br/>  })</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags of the instance, the only resource of the module that takes tags. Tags are `key=value` strings without whitespace; duplicates are removed. | `list(string)` | `[]` | no |
| <a name="input_user_passwords"></a> [user\_passwords](#input\_user\_passwords) | Passwords of the additional users, keyed like `users`, sent through the write-only `password_wo` argument so they never land in the state or the plan. Provide them from ephemeral sources or `TF_VAR_user_passwords`; bump `users[*].password_version` to apply a new value. Same complexity as `admin_user_password`. | `map(string)` | `{}` | no |
| <a name="input_users"></a> [users](#input\_users) | Map of additional users, keyed by a stable reference used for resource addressing and for `user_passwords` (renaming a key recreates the user). `roles` give `read`, `read_write`, `db_admin` or `sync` on exactly one of `database_name` or `any_database = true`. | <pre>map(object({<br/>    name             = string<br/>    password_version = optional(number, 1)<br/>    roles = optional(list(object({<br/>      role          = string<br/>      database_name = optional(string)<br/>      any_database  = optional(bool, false)<br/>    })), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_volume"></a> [volume](#input\_volume) | Storage volume: `type` is `sbs_5k` or `sbs_15k` (IOPS class) and `size_in_gb` a multiple of 5, at least 5; `null` lets the provider choose. The size can only grow. | <pre>object({<br/>    type       = optional(string, "sbs_5k")<br/>    size_in_gb = optional(number)<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_connection_host"></a> [connection\_host](#output\_connection\_host) | DNS name of the endpoint to connect to: the private endpoint when there is one, else the public endpoint, else null. It has SRV and TXT records but no A record: use a mongodb+srv:// connection string with TLS. |
| <a name="output_connection_port"></a> [connection\_port](#output\_connection\_port) | TCP port of the endpoint of connection\_host, null when the instance has no endpoint. |
| <a name="output_instance_certificate"></a> [instance\_certificate](#output\_instance\_certificate) | The PEM-encoded public TLS certificate of the instance, to verify the connection (not a secret). |
| <a name="output_instance_id"></a> [instance\_id](#output\_instance\_id) | The ID of the MongoDB instance. |
| <a name="output_instance_region"></a> [instance\_region](#output\_instance\_region) | The region where the MongoDB instance is deployed. |
| <a name="output_instance_version"></a> [instance\_version](#output\_instance\_version) | The MongoDB version of the instance. |
| <a name="output_manual_snapshots"></a> [manual\_snapshots](#output\_manual\_snapshots) | Manual snapshots by key: id and name; the id can be given to restore\_from\_snapshot\_id. |
| <a name="output_private_endpoint"></a> [private\_endpoint](#output\_private\_endpoint) | Private Network endpoint of the instance (ips, port, dns\_records), null when it has none. |
| <a name="output_project_id"></a> [project\_id](#output\_project\_id) | The ID of the Scaleway project of the instance (the provider default project when the project\_id input is null). |
| <a name="output_public_endpoint"></a> [public\_endpoint](#output\_public\_endpoint) | Public endpoint of the instance (port, dns\_record), null when it has none. |
| <a name="output_users"></a> [users](#output\_users) | Additional users by key: id and name. Passwords are never exposed. |
<!-- END_TF_DOCS -->

## Contributing

### Prerequisites

This module uses [mise](https://mise.jdx.dev/) for tool management:

```bash
# Install mise (if not already installed)
curl https://mise.run | sh

# Install required tools
mise install

# Install pre-commit hooks
pre-commit install --install-hooks

# Register the OpenSpec standards stores (once per machine)
mise run spec-setup
```

Changes are planned with [OpenSpec](https://github.com/Fission-AI/OpenSpec): `openspec/specs/` is the module's current contract and [AGENTS.md](AGENTS.md) routes to the engineering standards. Behaviour changes, new inputs, outputs or resources go through a change proposal (`/openspec-propose`) before any code.

### Development Workflow

1. Fork the repository
2. Create a feature branch
3. Make your changes (behaviour changes start with a change proposal, see above)
4. Run validation:
   ```bash
   tofu fmt -recursive
   tofu validate
   mise run test
   mise run spec-validate
   ```
5. Pre-commit hooks will automatically run on commit
6. Submit a merge request

[TESTING.md](TESTING.md) describes the unit suite and the integration run against a real Scaleway project.

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for details.

Copyright 2026 - This module is independently maintained and not affiliated with Scaleway.

## Disclaimer

This module is provided "as is" without warranty of any kind. Always test in non-production environments first.

---

[apache-shield]: https://img.shields.io/badge/License-Apache%202.0-blue
[apache]: https://opensource.org/licenses/Apache-2.0
[terraform-badge]: https://img.shields.io/badge/OpenTofu%20%7C%20Terraform-%E2%89%A5%201.11-7B42BC
[terraform-url]: https://opentofu.org
[scaleway-badge]: https://img.shields.io/badge/Scaleway%20provider-~%3E%202.93-4F0599
[scaleway-url]: https://registry.terraform.io/providers/scaleway/scaleway/latest
[release-badge]: https://img.shields.io/gitlab/v/release/leminnov/terraform/modules/scaleway-mongodb?sort=semver&logo=gitlab
[release-url]: https://gitlab.com/leminnov/terraform/modules/scaleway-mongodb/-/releases
[pipeline-badge]: https://gitlab.com/leminnov/terraform/modules/scaleway-mongodb/badges/main/pipeline.svg
[pipeline-url]: https://gitlab.com/leminnov/terraform/modules/scaleway-mongodb/-/pipelines?ref=main
[github-badge]: https://img.shields.io/badge/GitHub-mirror-181717?logo=github
[github-url]: https://github.com/tf-scaleway-modules/terraform-scaleway-mongodb
