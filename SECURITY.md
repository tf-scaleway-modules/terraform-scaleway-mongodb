# Security

## Reporting a vulnerability

Do not open a public issue. Report it privately through
[GitHub private vulnerability reporting](https://github.com/tf-scaleway-modules/terraform-scaleway-mongodb/security/advisories/new).
See the [organization security policy](https://github.com/tf-scaleway-modules/.github/blob/main/SECURITY.md)
for scope and response times.

## What lands in state

| Item | In state | In plan file | Mitigation |
|------|----------|--------------|------------|
| `admin_user_password` | No (write-only `password_wo`) | No (ephemeral input) | Bump `admin_user.password_version` to rotate |
| `user_passwords` | No (write-only `password_wo`) | No (ephemeral input) | Bump `users[*].password_version` to rotate |
| `admin_user.name`, `users[*].name`, roles | Yes (not secret) | Yes | None needed |
| `restore_from_snapshot_id`, `manual_snapshots[*].expires_at` | Yes (snapshot ID, timestamp; not secret) | Yes | None needed |
| `tls_certificate` / `instance_certificate` output | Yes (public certificate, not sensitive) | Yes | None needed |
| Endpoint IPs, ports and DNS names | Yes | Yes | None needed |

The provider's write-only support is proven by its schema: `password_wo` is `WriteOnly: true` on `scaleway_mongodb_instance` and `scaleway_mongodb_user` (provider 2.93.0, `internal/services/mongodb/instance.go` and `user.go`). The module never uses the `password` argument. The Scaleway provider is built on the SDKv2 shim, which can keep write-only values in the private data of a saved plan file even when the input is ephemeral (seen on other Scaleway modules; the integration run unpacks the plan file of this module and found no password, but the behaviour belongs to the provider and may change). **Treat saved plan files as secrets: never persist, upload or commit them.** State and `tofu show -json` stay clean. State must be stored encrypted with restricted access. `*.tfstate*`, `*.tfvars` and plan files must never be committed.

## Network exposure

- **Private network first.** The module refuses to plan without `private_network` unless `public_endpoint = true`.
- **The public endpoint has no IP allow-list.** Neither the provider (2.93.0) nor the Managed MongoDB schema offers any ACL or allow-list. A public instance is protected by TLS and the password only: use random passwords of 24 or more characters, and prefer a private network. The check `public_endpoint_enabled` warns at every plan.
- **The provider applies the public endpoint at creation only.** Setting `public_endpoint = false` on an instance created public does not close it: the instance is STILL PUBLIC until it is replaced. The check `public_endpoint_matches_instance` warns.
- **TLS is always on** and cannot be disabled; verify the connection with the `instance_certificate` output.

## Snapshots and restore

- A snapshot contains the data and the users of the instance. Treat it like the instance: the permission to read or restore it is the permission to read the data.
- **A restored instance keeps the users and passwords of the snapshot**, so the credentials valid on the source instance are valid on the restored one. Rotate them after a restore intended for another purpose.
- Snapshots outlive the deletion of the instance until `expires_at`; set the shortest expiry that fits your recovery needs. Automated snapshots follow `snapshot_schedule`.
- `db_admin` or `read_write` on `any_database = true` gives a user write access to every database; the check `users_any_database_privileged` warns.

## Least-privilege permission sets

The module and its integration run need these Scaleway IAM permission sets on the Project in which the resources are created:

| Permission set | Why |
|----------------|-----|
| `MongoDBFullAccess` | create, read, update and delete the instance, users and snapshots |
| `PrivateNetworksFullAccess` | attach the instance to a Private Network (and create it in the examples and the fixture) |

To attach the instance to an existing Private Network, `MongoDBFullAccess` plus `PrivateNetworksReadOnly` is enough. `PrivateNetworksFullAccess` is needed only where the Private Network is created too (the examples and the integration fixture). The names were checked with `scw iam permission-set list`. The integration run in `least` mode (`SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`) uses a key restricted to these sets; the key is created by the maintainers, never by the test suite.

## Rotation

| Secret | Who | Procedure |
|--------|-----|-----------|
| Admin and user passwords | The module consumer | Set a new value in the ephemeral input and increment `password_version` |
| Integration sandbox keys (`SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `*_LEAST`) | A maintainer | Create the new API key in the sandbox Project, replace the environment secrets of the GitHub environment `scaleway-sandbox` (restricted to `main` and `v*` tags), run the integration workflow, then delete the old key |
