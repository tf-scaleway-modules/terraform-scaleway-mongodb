# users Specification

## Purpose
Additional MongoDB users of the instance, with their roles per database and their write-only passwords.

## ADDED Requirements

### Requirement: Users
The module SHALL create one `scaleway_mongodb_user` per entry of `users`, addressed by the map key, on the instance, with `name`, `password_version` (default `1`) and a list of `roles`. The password comes from `user_passwords[<key>]` through the write-only `password_wo`.

#### Scenario: One user
- **WHEN** `users = { app = { name = "app_user", roles = [{ role = "read_write", database_name = "app" }] } }` and `user_passwords = { app = "..." }`
- **THEN** one user `app_user` is planned with the role `read_write` on `app` and a write-only password at version 1

#### Scenario: No users
- **WHEN** `users` is `{}`
- **THEN** no user resource is planned

#### Scenario: Missing password
- **WHEN** a key of `users` has no entry in `user_passwords`
- **THEN** the plan is rejected with "Every key of users needs a password in user_passwords."

#### Scenario: Renaming a map key
- **WHEN** a key of `users` is renamed
- **THEN** the user is replaced; the README tells callers to keep keys stable

### Requirement: Roles
Each role SHALL have `role` among `read`, `read_write`, `db_admin` and `sync`, and exactly one of `database_name` and `any_database = true`.

#### Scenario: Unknown role
- **WHEN** a role is `"owner"`
- **THEN** the plan is rejected with "role must be one of read, read_write, db_admin, sync."

#### Scenario: Both targets
- **WHEN** a role sets `database_name` and `any_database = true`
- **THEN** the plan is rejected with "Each role needs exactly one of database_name or any_database = true."

#### Scenario: No target
- **WHEN** a role sets neither
- **THEN** the plan is rejected with the same message

#### Scenario: Any database
- **WHEN** a role is `{ role = "read", any_database = true }`
- **THEN** the user is planned with the role `read` on any database

### Requirement: User names
Every `users[*].name` SHALL be unique among users and contain only letters, digits, hyphens and underscores. `users[*].password_version` SHALL be 1 or greater.

#### Scenario: Duplicate name
- **WHEN** two entries of `users` have the same `name`
- **THEN** the plan is rejected with "users[*].name must be unique."

#### Scenario: Invalid name
- **WHEN** `name = "app user"`
- **THEN** the plan is rejected with "users[*].name must contain only letters, digits, hyphens and underscores."

### Requirement: Password rotation
A new password SHALL be applied by changing the value in `user_passwords` and incrementing `users[*].password_version`; a changed value with the same version is ignored by the provider.

#### Scenario: Rotation
- **WHEN** the caller sets a new password and increments `password_version`
- **THEN** the plan shows an in-place update of the user and the password is applied

### Requirement: Blue/green upgrade
Users depend on the instance id; after a version upgrade that changes the instance id, the provider may need a second apply to reconcile them. The README SHALL document it.

#### Scenario: Upgrade with users
- **WHEN** the version upgrade changes the instance id
- **THEN** a second apply reconciles the users and the next plan is empty

### Requirement: Broad role warning
The check `users_any_database_privileged` SHALL warn when a user has the role `db_admin` or `read_write` with `any_database = true`, because it grants write or administrative access to every database of the instance, present and future.

#### Scenario: Privileged on any database
- **WHEN** a user has `{ role = "read_write", any_database = true }` or `{ role = "db_admin", any_database = true }`
- **THEN** the plan succeeds and the check warns "A user has db_admin or read_write on any_database: it can write to every database of the instance. Grant the role on named databases instead."

#### Scenario: Read on any database
- **WHEN** a user has `{ role = "read", any_database = true }` or `read_write` on a named database
- **THEN** the check does not warn
