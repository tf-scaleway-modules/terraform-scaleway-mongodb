# snapshots Specification

## Purpose
Manual snapshots of the instance with a mandatory expiry, complementing the automated schedule, and the means to restore from them.

## ADDED Requirements

### Requirement: Manual snapshots
The module SHALL create one `scaleway_mongodb_snapshot` per entry of `manual_snapshots`, addressed by the map key, on the instance, with `expires_at` (RFC 3339, required) and an optional `name` (the provider generates one when null).

#### Scenario: One snapshot
- **WHEN** `manual_snapshots = { before_upgrade = { name = "before-upgrade", expires_at = "2030-01-31T00:00:00Z" } }`
- **THEN** one snapshot named `before-upgrade` is planned with that expiry

#### Scenario: No snapshots
- **WHEN** `manual_snapshots` is `{}`
- **THEN** no snapshot resource is planned

### Requirement: Mandatory valid expiry
Every `manual_snapshots[*].expires_at` SHALL be a UTC RFC 3339 timestamp ending in `Z` (the form the provider reads back, so the plan stays empty); an entry without it is a type error. The provider does not allow removing an expiry once set, so none is ever omitted.

#### Scenario: Missing expiry
- **WHEN** an entry has no `expires_at`
- **THEN** the configuration is rejected with a type error

#### Scenario: Malformed expiry
- **WHEN** `expires_at = "next year"`
- **THEN** the plan is rejected with "manual_snapshots[*].expires_at must be a UTC RFC 3339 timestamp such as 2030-01-31T00:00:00Z."

### Requirement: Expiry within one year
The API refuses an `expires_at` more than one year ahead, so the plan SHALL fail when an entry expires later than one year from the plan time.

#### Scenario: Expiry too far ahead
- **WHEN** `expires_at` is two years ahead
- **THEN** the plan is rejected with "manual_snapshots[*].expires_at must be within one year from now: the API refuses a later expiry."

#### Scenario: Expiry within a year
- **WHEN** `expires_at` is 30 days ahead
- **THEN** the plan succeeds

### Requirement: Snapshot names
`manual_snapshots[*].name`, when set, SHALL contain only letters, digits, hyphens and underscores.

#### Scenario: Invalid name
- **WHEN** `name = "before upgrade"`
- **THEN** the plan is rejected with "manual_snapshots[*].name must contain only letters, digits, hyphens and underscores."

### Requirement: Expired snapshot warning
The check `manual_snapshot_expired` SHALL warn when an `expires_at` is already in the past, because the service deletes the snapshot and the provider would recreate it at every apply.

#### Scenario: Past expiry
- **WHEN** `expires_at = "2020-01-01T00:00:00Z"`
- **THEN** the plan succeeds and the check warns "A manual snapshot expires in the past: the service deletes it and the next apply recreates it."

#### Scenario: Future expiry
- **WHEN** every `expires_at` is in the future
- **THEN** the check does not warn

### Requirement: Snapshot outputs and restore
The `manual_snapshots` output SHALL expose `id` and `name` per key, so that the id can be given to `restore_from_snapshot_id` of another module call. Snapshots outlive the instance deletion until their expiry.

#### Scenario: Restore chain
- **WHEN** a snapshot id from the `manual_snapshots` output is passed as `restore_from_snapshot_id` of a second module call
- **THEN** the second call plans an instance restored from that snapshot
