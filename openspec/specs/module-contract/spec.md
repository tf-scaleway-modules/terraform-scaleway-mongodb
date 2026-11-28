# module-contract Specification

## Purpose
Supported tool and provider versions, input and output contract, defaults, types, write-only password handling and identifier validation of the module.

## Requirements

### Requirement: Supported tool and provider versions
The module SHALL declare `required_version = ">= 1.11.0"` and the provider `scaleway/scaleway` with version constraint `~> 2.93` in `versions.tf`. Both OpenTofu and Terraform SHALL accept the module at that floor; the single `required_version` constraint serves both and no OpenTofu-only construct is used.

#### Scenario: Older OpenTofu or Terraform
- **WHEN** the module is initialised with OpenTofu or Terraform older than 1.11.0
- **THEN** initialisation fails on the `required_version` constraint

#### Scenario: Provider constraint
- **WHEN** the module is initialised
- **THEN** the `scaleway/scaleway` provider is selected within `~> 2.93`

#### Scenario: Older provider locked by the caller
- **WHEN** the caller's lock file pins `scaleway/scaleway` 2.90.0
- **THEN** `init` fails until the caller runs `init -upgrade`

#### Scenario: Terraform consumer
- **WHEN** the module and each example under `examples/` are initialised with `terraform init -backend=false` and checked with `terraform validate` on Terraform 1.11.0 or later
- **THEN** validation succeeds, exactly as with OpenTofu

### Requirement: No provider or backend configuration
The module SHALL NOT contain a `provider` block or a `backend` block; the caller configures the Scaleway provider (credentials, default region, default project). Only the examples contain a `provider` block.

#### Scenario: Caller owns the provider
- **WHEN** a caller uses the module
- **THEN** the Scaleway provider configuration comes from the caller, and the module only declares `required_providers`

### Requirement: Required and optional inputs
The module SHALL expose 17 input variables, of which exactly `name` (string) and `node_type` (string) are required; every other input has a default. `mongodb_version` and `restore_from_snapshot_id` default to `null` and exactly one of them MUST be set (see the instance capability).

#### Scenario: Only required inputs set for a private instance
- **WHEN** the caller sets `name`, `node_type`, `mongodb_version`, `private_network = { pn_id = ... }`, `admin_user` and `admin_user_password`
- **THEN** the inputs are accepted, with no additional user and no manual snapshot

#### Scenario: Missing required input
- **WHEN** the caller omits `name` or `node_type`
- **THEN** the configuration is rejected because the variable has no value

### Requirement: Input defaults
The optional inputs SHALL default to `null` (scalars and objects without a natural empty value), `false`, `1`, or an empty list, map or object as listed in the scenarios.

#### Scenario: Secure defaults
- **WHEN** the caller sets only the inputs required for a private instance
- **THEN** the automated snapshot schedule is enabled every 24 hours with 7 days of retention, `public_endpoint` is `false` and the volume type is `sbs_5k`

#### Scenario: Null defaults
- **WHEN** the caller sets only the required inputs
- **THEN** `mongodb_version`, `restore_from_snapshot_id`, `project_id`, `region`, `private_network`, `admin_user` and `admin_user_password` are `null`

#### Scenario: Other defaults
- **WHEN** the caller sets only the required inputs
- **THEN** `node_number` is `1`, `volume` is `{}` (type `sbs_5k`, size chosen by the provider), `tags` is `[]`, and `users`, `user_passwords` and `manual_snapshots` are `{}`

### Requirement: Input types
Each input SHALL have a declared type (no `any`): strings, numbers and booleans for scalar settings, `list(string)` for `tags`, `map(string)` for `user_passwords`, and objects or maps of objects for `volume`, `admin_user`, `private_network`, `snapshot_schedule`, `users` and `manual_snapshots`.

#### Scenario: Map-typed tags
- **WHEN** the caller passes a map to `tags`
- **THEN** the configuration is rejected with a type error

#### Scenario: Wrong type
- **WHEN** the caller passes a non-numeric value to `snapshot_schedule.frequency_hours`
- **THEN** the configuration is rejected with a type error

### Requirement: Identifier and name validation
`project_id`, when set, SHALL be a lowercase UUID. `name`, `node_type` and every `users[*].name` and `manual_snapshots[*].name` SHALL match the characters the API accepts. `region`, when set, SHALL look like a Scaleway region (`xx-xxx`).

#### Scenario: Invalid project ID
- **WHEN** `project_id = "1234"`
- **THEN** the plan is rejected with "Project ID must be a valid UUID format."

#### Scenario: Invalid instance name
- **WHEN** `name = "my db"`
- **THEN** the plan is rejected with "Name must contain only letters, digits, hyphens and underscores."

#### Scenario: Invalid node type
- **WHEN** `node_type = "MGDB PLAY2"`
- **THEN** the plan is rejected with "node_type must contain only letters, digits, hyphens and underscores."

#### Scenario: Invalid region
- **WHEN** `region = "paris"`
- **THEN** the plan is rejected with "region must look like fr-par."

### Requirement: Tags
`tags` SHALL be a list of `key=value` strings (family convention), each without whitespace and with a non-empty key; duplicates are removed before they are sent.

#### Scenario: Tag without equals sign
- **WHEN** `tags = ["prod"]`
- **THEN** the plan is rejected with "Each tag must be a key=value string without whitespace."

#### Scenario: Valid tags
- **WHEN** `tags = ["env=prod", "team=data"]`
- **THEN** the inputs are accepted

### Requirement: Write-only password inputs
Every password SHALL be sent through the provider's write-only `password_wo` argument with a `password_wo_version`: the admin password as `admin_user_password` with `admin_user.password_version`, each user password as `user_passwords[<users key>]` with `users[*].password_version`. `password_version` defaults to `1`. The `password` argument is never used and no password is stored in state.

#### Scenario: Write-only admin password
- **WHEN** `admin_user = { name = "admin" }` and `admin_user_password` are set
- **THEN** the instance receives the value through `password_wo` with `password_wo_version = 1` and no `password`

#### Scenario: Changing a write-only password
- **WHEN** the caller increments `admin_user.password_version` or `users[*].password_version` together with the new password
- **THEN** the new password is applied

### Requirement: Ephemeral password inputs
`admin_user_password` and `user_passwords` SHALL be declared `sensitive` and `ephemeral`, so no password appears in state or in the plan file; the integration run proves it by searching a random sentinel in the plan JSON, the state and the plan file. Every key of `user_passwords` MUST be a key of `users`.

#### Scenario: Ephemeral source
- **WHEN** the passwords come from ephemeral sources
- **THEN** the plan succeeds and the values appear neither in state nor in the plan file

#### Scenario: Unknown user key
- **WHEN** `user_passwords` has a key that is not in `users`
- **THEN** the plan is rejected with "user_passwords keys must be keys of users."

### Requirement: Password complexity
`admin_user_password` and every `user_passwords` value SHALL be 12 to 63 characters long and contain at least one uppercase letter, one lowercase letter, one digit and one special character from `!@#$%^&*()_+-=[]{}|;:,.<>?`. The 12 to 63 character range is the one documented by the Scaleway console and SHALL be confirmed against the API in the real-account test.

#### Scenario: Admin password too short
- **WHEN** `admin_user_password = "Ab1!"`
- **THEN** the plan is rejected with "Password must be 12-63 characters with at least one uppercase, lowercase, digit, and special character."

#### Scenario: Admin password without a digit
- **WHEN** `admin_user_password = "Password!!Password!!"`
- **THEN** the plan is rejected with the same message

#### Scenario: User password without a special character
- **WHEN** `user_passwords = { app = "Passw0rdOnlyLetters" }`
- **THEN** the plan is rejected with "User passwords must be 12-63 characters with at least one uppercase, lowercase, digit, and special character."

### Requirement: Outputs
The module SHALL expose 11 outputs: `project_id`, `instance_id`, `instance_region`, `instance_version`, `instance_certificate`, `private_endpoint`, `public_endpoint`, `connection_host`, `connection_port`, `users` and `manual_snapshots`. Input echoes and password-bearing outputs do not exist.

#### Scenario: Output set
- **WHEN** the module is applied
- **THEN** the outputs above are available and no output carries a password or an echo of an input

#### Scenario: Project of the instance
- **WHEN** `project_id` is null
- **THEN** the `project_id` output is the project the provider selected for the instance

### Requirement: Outputs are not sensitive
No output SHALL be sensitive. `instance_certificate` is the public certificate of the instance (not a secret); the `users` output SHALL NOT include passwords.

#### Scenario: Certificate output
- **WHEN** the outputs are displayed by `tofu output`
- **THEN** `instance_certificate` is shown in clear

#### Scenario: No user password in outputs
- **WHEN** users are created
- **THEN** the `users` output contains only `id` and `name` per user key

### Requirement: Endpoint outputs
`private_endpoint` SHALL be an object with `ips`, `port` and `dns_records`, and `public_endpoint` an object with `port` and `dns_record`, each `null` when the endpoint does not exist. `connection_host` SHALL be the first DNS name of the private endpoint, or the DNS name of the public endpoint when there is no private endpoint; `connection_port` the port of the same endpoint.

#### Scenario: SRV connection
- **WHEN** a consumer reads `connection_host`
- **THEN** the output description and the README say the name has SRV and TXT records but no A record (verified on a real instance), so a `mongodb+srv://` connection string is used

#### Scenario: Private-only instance
- **WHEN** `private_network` is set and `public_endpoint` is `false`
- **THEN** the `public_endpoint` output is `null` and `connection_host` is the private DNS name

#### Scenario: Public-only instance
- **WHEN** `public_endpoint = true` and `private_network` is null
- **THEN** the `private_endpoint` output is `null` and `connection_host` is the public DNS name

### Requirement: Examples
`examples/minimal` and `examples/complete` SHALL each contain `versions.tf`, `providers.tf`, `main.tf` and `outputs.tf`. The only `provider` block of the repository outside the integration fixture lives in `examples/<name>/providers.tf`; `main.tf` of an example has none.

#### Scenario: Provider block placement
- **WHEN** the repository is searched for `provider "scaleway"`
- **THEN** it is found only in `examples/*/providers.tf` and `tests/integration/providers.tf`

#### Scenario: Example validity
- **WHEN** each example is initialised with `tofu init -backend=false` and `terraform init -backend=false` and validated
- **THEN** validation succeeds

### Requirement: CI jobs
`.github/workflows/ci.yml` SHALL define `validate-opentofu` (including `tofu test`), `validate-terraform`, `validate-examples`, `validate-tflint`, `security-trivy`, `pre-commit` and `openspec`, and the `create-release` job of `release.yml` SHALL list the validation, scan and `verify-changelog` jobs in `needs:`. GitHub is the source of truth; a workflow pushes `main` and the `v*` tags to the read-only GitLab backup mirror. Every trivy finding is fixed or justified in `.trivyignore.yaml`.

#### Scenario: Failing unit test blocks the release
- **WHEN** a unit test fails on a tag workflow run
- **THEN** `create-release` does not run

#### Scenario: Unit suite without credentials
- **WHEN** `tofu test` runs with no Scaleway credentials
- **THEN** every run passes or fails on its own assertions, without any network call beyond `init`

#### Scenario: Unjustified trivy finding
- **WHEN** `trivy config` reports a MEDIUM or higher finding with no entry in `.trivyignore.yaml`
- **THEN** `security:trivy` fails

### Requirement: Unit test suite
`tests/main.tftest.hcl` SHALL use a mock provider and `command = plan` only, so it needs no account, and SHALL be run by `mise run test`.

#### Scenario: Run locally
- **WHEN** `mise run test` is executed
- **THEN** `tofu test` runs the suite

### Requirement: Integration suite
`tests/integration/` SHALL hold a root fixture (`main.tf`, `providers.tf`) and `run.sh`, run by `mise run test-integration` and the workflow `.github/workflows/integration.yml`. Every run SHALL use the prefix `tfmod-mongodb-it-<suffix>` (`RUN_SUFFIX`, else epoch), apply, assert with `scw`, require an empty second plan, destroy through `trap cleanup EXIT INT TERM`, and only list what still carries the prefix. Test passwords are random, 24+ characters, via `TF_VAR_*`, never in argv.

#### Scenario: Failure during assertions
- **WHEN** a server-side assertion fails
- **THEN** `run.sh` exits non-zero after destroying the resources it created

#### Scenario: Interrupted run
- **WHEN** `run.sh` receives SIGINT or SIGTERM
- **THEN** the cleanup destroys what was created

#### Scenario: Failed destroy
- **WHEN** the destroy fails
- **THEN** `run.sh` exits non-zero, keeps the state directory, and prints the resources listed under the prefix

#### Scenario: Leftover detection
- **WHEN** a resource named `tfmod-mongodb-it-*` exists after the destroy
- **THEN** `run.sh` fails and names it, without deleting anything by prefix

#### Scenario: Secret in plan or state
- **WHEN** the plan JSON (`tofu show -json`), the plan file or `tofu state pull` contains one of the random passwords
- **THEN** `run.sh` fails; the search uses the password from a file descriptor, never from argv, and prints none of the content

#### Scenario: Smoke ping without password in argv
- **WHEN** `mongosh` is installed
- **THEN** `run.sh` runs `mongosh --nodb --file ping.js`, and the script reads the host and credentials from `process.env`, so neither the password nor a connection string with credentials appears in argv; without `mongosh` the ping is reported as skipped

### Requirement: Integration modes and credentials
Mode `owner` SHALL use `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID`; mode `least` SHALL use `SCW_ACCESS_KEY_LEAST` and `SCW_SECRET_KEY_LEAST` and print `SKIPPED` when they are unset. The integration workflow SHALL do nothing but print `SKIPPED` unless the owner secrets are set, and SHALL never run on pull requests. The suite never creates IAM keys.

#### Scenario: Least-privilege keys absent
- **WHEN** `SCW_ACCESS_KEY_LEAST` is not set
- **THEN** `run.sh` runs the owner mode and prints that the least-privilege run was SKIPPED

#### Scenario: Credentials not provided in CI
- **WHEN** `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` or `SCW_DEFAULT_PROJECT_ID` is not set
- **THEN** the job `test:integration:scaleway` does not run (`when: never`)

### Requirement: Integration restore step
The owner run SHALL restore a second instance from the manual snapshot of the fixture, assert it is ready with the same version, require an empty plan, and destroy both instances.

#### Scenario: Restore
- **WHEN** the owner run reaches the restore step
- **THEN** the restored instance is ready, its plan is empty and both instances are destroyed at the end

### Requirement: Testing documentation and compatibility table
`TESTING.md` SHALL describe the unit and integration suites, their costs and the public exposure window of the fixture. `SECURITY.md` SHALL describe what lands in state, the absence of an IP allow-list, always-on TLS, the implications of snapshots and restore, and the least-privilege permission sets. The README compatibility table SHALL record, per module version, the tool and provider versions, the scenarios applied and the date.

#### Scenario: Security documentation
- **WHEN** `SECURITY.md` is read
- **THEN** it states that the public endpoint has no IP allow-list and TLS is always on, that a restored instance keeps the users and passwords of the snapshot and snapshot data outlives the instance until `expires_at`, and that the least-privilege sets are `MongoDBFullAccess` and `PrivateNetworksFullAccess` on the project

#### Scenario: Exposure window documented
- **WHEN** `TESTING.md` is read
- **THEN** it records that the fixture instance is public (TLS, random password of at least 24 characters, empty database) from creation to destroy

#### Scenario: Release without a compatibility row
- **WHEN** a version is released
- **THEN** the README compatibility table has a row for it naming the applied scenarios, the tool and provider versions and the date
