# instance Specification

## Purpose
The MongoDB instance itself: version or restore source, node type and number, storage volume, admin user, snapshot schedule, tags, region and project, and its TLS certificate.

## ADDED Requirements

### Requirement: Instance creation
The module SHALL create exactly one `scaleway_mongodb_instance` named by `name`, of node type `node_type` with `node_number` nodes, in `region` and `project_id` (provider defaults when null), with `tags` deduplicated.

#### Scenario: Single instance
- **WHEN** the module is planned with valid inputs
- **THEN** one MongoDB instance is planned with the given name, node type and node number

#### Scenario: Duplicate tags
- **WHEN** `tags = ["env=prod", "env=prod"]`
- **THEN** the instance receives `["env=prod"]`

### Requirement: Node number
`node_number` SHALL be `1` (standalone) or `3` (replica set with high availability); other values are rejected.

#### Scenario: Two nodes
- **WHEN** `node_number = 2`
- **THEN** the plan is rejected with "node_number must be 1 (standalone) or 3 (replica set)."

### Requirement: Version or restore source
Exactly one of `mongodb_version` and `restore_from_snapshot_id` SHALL be set (the input cannot be named `version`: that name is reserved for module blocks). `mongodb_version` SHALL be a `major.minor` string such as `7.0`, the form the API accepts and returns; a patch level is rejected. A restored instance takes its version, data, users and passwords from the snapshot: the credentials that were valid on the source instance are valid on the restored one.

#### Scenario: Neither set
- **WHEN** `mongodb_version` and `restore_from_snapshot_id` are both null
- **THEN** the plan is rejected with "Set exactly one of mongodb_version or restore_from_snapshot_id."

#### Scenario: Both set
- **WHEN** both are set
- **THEN** the plan is rejected with the same message

#### Scenario: Patch version
- **WHEN** `mongodb_version = "8.0.1"`
- **THEN** the plan is rejected with "mongodb_version must be major.minor, for example 8.0."

#### Scenario: Version upgrade
- **WHEN** the caller raises `mongodb_version` from `7.0` to `8.0`
- **THEN** the provider upgrades the instance, possibly with a new instance id, and `instance_id` follows; users may need a second apply to reconcile (documented in the README)

### Requirement: Admin user
The initial admin user SHALL be created from `admin_user` (`name`, `password_version`) and `admin_user_password`, which MUST be set together and only without `restore_from_snapshot_id`. The name SHALL contain only letters, digits, hyphens and underscores.

#### Scenario: Admin user without password
- **WHEN** `admin_user` is set and `admin_user_password` is null
- **THEN** the plan is rejected with "admin_user and admin_user_password must be set together, or both be null."

#### Scenario: Admin user with a snapshot restore
- **WHEN** `restore_from_snapshot_id` and `admin_user` are both set
- **THEN** the plan is rejected with "admin_user, admin_user_password and mongodb_version cannot be set with restore_from_snapshot_id."

#### Scenario: Missing admin user on a new instance
- **WHEN** `mongodb_version` is set and `admin_user` is null
- **THEN** the plan is rejected with "admin_user and admin_user_password are required unless restore_from_snapshot_id is set."

#### Scenario: Invalid admin user name
- **WHEN** `admin_user = { name = "my admin" }`
- **THEN** the plan is rejected with "admin_user.name must contain only letters, digits, hyphens and underscores."

#### Scenario: Invalid password version
- **WHEN** `admin_user.password_version = 0`
- **THEN** the plan is rejected with "password_version must be 1 or greater."

### Requirement: Restore from snapshot
`restore_from_snapshot_id`, when set, SHALL be a snapshot UUID (plain or `region/uuid`) and creates the instance from that snapshot; changing it replaces the instance.

#### Scenario: Restore
- **WHEN** `restore_from_snapshot_id` is a valid snapshot id and `mongodb_version` and `admin_user` are null
- **THEN** the instance is planned with `snapshot_id` and without `user_name`, `password_wo` or `version`

#### Scenario: Invalid snapshot id
- **WHEN** `restore_from_snapshot_id = "snap"`
- **THEN** the plan is rejected with "restore_from_snapshot_id must be a UUID, optionally prefixed by the region (fr-par/uuid)."

### Requirement: Volume
`volume.type` SHALL be `sbs_5k` (default) or `sbs_15k`. `volume.size_in_gb`, when set, SHALL be a multiple of 5 and at least 5; `null` lets the provider choose. The size can only grow.

#### Scenario: Invalid volume type
- **WHEN** `volume = { type = "lssd" }`
- **THEN** the plan is rejected with "volume.type must be sbs_5k or sbs_15k."

#### Scenario: Size not a multiple of 5
- **WHEN** `volume = { size_in_gb = 12 }`
- **THEN** the plan is rejected with "volume.size_in_gb must be a multiple of 5, at least 5."

### Requirement: Automated snapshot schedule
`snapshot_schedule` SHALL default to `{ enabled = true, frequency_hours = 24, retention_days = 7 }` and always send all three values to the instance so that the provider's computed values cause no diff. `frequency_hours` and `retention_days` SHALL be at least 1.

#### Scenario: Default schedule
- **WHEN** `snapshot_schedule` is not set
- **THEN** the instance has `is_snapshot_schedule_enabled = true`, `snapshot_schedule_frequency_hours = 24`, `snapshot_schedule_retention_days = 7`

#### Scenario: Invalid frequency
- **WHEN** `snapshot_schedule = { frequency_hours = 0 }`
- **THEN** the plan is rejected with "snapshot_schedule.frequency_hours and retention_days must be 1 or greater."

#### Scenario: Schedule disabled
- **WHEN** `snapshot_schedule = { enabled = false }`
- **THEN** the plan succeeds and the check `snapshot_schedule_disabled` warns "Automated snapshots are disabled: only manual_snapshots protect the data."

### Requirement: Empty second plan
All values the provider reads back (`version`, `node_type` case-insensitively, volume, schedule) SHALL be sent in the form the server returns, so that a plan after apply is empty.

#### Scenario: Plan after apply
- **WHEN** the module is applied and planned again without any change
- **THEN** the second plan is empty (verified against a real account before release)
