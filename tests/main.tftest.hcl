mock_provider "scaleway" {
  mock_resource "scaleway_mongodb_instance" {
    defaults = {
      id = "fr-par/11111111-2222-3333-4444-555555555555"
    }
  }

  mock_resource "scaleway_mongodb_user" {
    defaults = {
      id = "fr-par/11111111-2222-3333-4444-555555555555/app_user"
    }
  }

  mock_resource "scaleway_mongodb_snapshot" {
    defaults = {
      id = "fr-par/99999999-2222-3333-4444-555555555555"
    }
  }
}

variables {
  name                = "test-mongodb"
  node_type           = "MGDB-PLAY2-NANO"
  mongodb_version     = "8.0"
  admin_user          = { name = "admin" }
  admin_user_password = "Abcdef1!xyz0123"
  private_network     = { pn_id = "11111111-2222-3333-4444-555555555555" }
}

# ------------------------------------------------------------------------------
# Happy paths
# ------------------------------------------------------------------------------
run "private_only" {
  command = plan

  assert {
    condition     = length(scaleway_mongodb_instance.this.private_network) == 1 && length(scaleway_mongodb_instance.this.public_network) == 0 && scaleway_mongodb_instance.this.node_number == 1
    error_message = "A private instance gets the private endpoint only, with one node by default"
  }
}

run "public_only" {
  command = plan

  variables {
    public_endpoint = true
    private_network = null
  }

  expect_failures = [check.public_endpoint_enabled]

  assert {
    condition     = length(scaleway_mongodb_instance.this.private_network) == 0 && length(scaleway_mongodb_instance.this.public_network) == 1
    error_message = "public_endpoint without private_network plans the public endpoint only"
  }
}

run "private_and_public" {
  command = plan

  variables {
    public_endpoint = true
  }

  expect_failures = [check.public_endpoint_enabled]

  assert {
    condition     = length(scaleway_mongodb_instance.this.private_network) == 1 && length(scaleway_mongodb_instance.this.public_network) == 1
    error_message = "Both endpoints are planned"
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = scaleway_mongodb_instance.this.is_snapshot_schedule_enabled && scaleway_mongodb_instance.this.snapshot_schedule_frequency_hours == 24 && scaleway_mongodb_instance.this.snapshot_schedule_retention_days == 7 && scaleway_mongodb_instance.this.volume_type == "sbs_5k"
    error_message = "Defaults: schedule every 24 hours kept 7 days, sbs_5k volume"
  }
}

run "write_only_admin_password" {
  command = plan

  variables {
    admin_user = { name = "admin", password_version = 3 }
  }

  assert {
    condition     = scaleway_mongodb_instance.this.user_name == "admin" && scaleway_mongodb_instance.this.password_wo_version == 3 && scaleway_mongodb_instance.this.password == null
    error_message = "The admin password must reach the instance through password_wo with its version and never as password"
  }
}

run "volume_and_node_number" {
  command = plan

  variables {
    node_number = 3
    volume      = { type = "sbs_15k", size_in_gb = 20 }
  }

  assert {
    condition     = scaleway_mongodb_instance.this.node_number == 3 && scaleway_mongodb_instance.this.volume_type == "sbs_15k" && scaleway_mongodb_instance.this.volume_size_in_gb == 20
    error_message = "node_number and volume are passed as is"
  }
}

run "schedule_custom" {
  command = plan

  variables {
    snapshot_schedule = { frequency_hours = 12, retention_days = 30 }
  }

  assert {
    condition     = scaleway_mongodb_instance.this.snapshot_schedule_frequency_hours == 12 && scaleway_mongodb_instance.this.snapshot_schedule_retention_days == 30
    error_message = "The schedule is passed as is"
  }
}

run "tags_deduplicated" {
  command = plan

  variables {
    tags = ["env=prod", "env=prod", "team=data"]
  }

  assert {
    condition     = length(scaleway_mongodb_instance.this.tags) == 2
    error_message = "Duplicate tags are removed"
  }
}

run "project_id_direct" {
  command = plan

  variables {
    project_id = "99999999-2222-3333-4444-555555555555"
  }

  assert {
    condition     = scaleway_mongodb_instance.this.project_id == "99999999-2222-3333-4444-555555555555"
    error_message = "project_id must be used as is"
  }
}

run "restore_from_snapshot" {
  command = plan

  variables {
    mongodb_version          = null
    admin_user               = null
    admin_user_password      = null
    restore_from_snapshot_id = "fr-par/99999999-2222-3333-4444-555555555555"
  }

  assert {
    condition     = scaleway_mongodb_instance.this.snapshot_id == "fr-par/99999999-2222-3333-4444-555555555555" && scaleway_mongodb_instance.this.user_name == null
    error_message = "A restored instance sends snapshot_id and no version, user or password"
  }
}

run "users_with_roles_and_write_only_passwords" {
  command = plan

  variables {
    users = {
      app  = { name = "app_user", roles = [{ role = "read_write", database_name = "app" }, { role = "read", database_name = "logs" }] }
      scan = { name = "scan_user", password_version = 2, roles = [{ role = "read", any_database = true }] }
    }
    user_passwords = {
      app  = "Abcdef1!xyz0123"
      scan = "Zyxwvu9#tsr4321"
    }
  }

  assert {
    condition     = length(scaleway_mongodb_user.this) == 2 && length(scaleway_mongodb_user.this["app"].roles) == 2 && scaleway_mongodb_user.this["scan"].password_wo_version == 2 && anytrue([for r in scaleway_mongodb_user.this["scan"].roles : r.any_database]) && scaleway_mongodb_user.this["scan"].password == null
    error_message = "Users are created per key with their roles and write-only passwords"
  }
}

run "no_users_by_default" {
  command = plan

  assert {
    condition     = length(scaleway_mongodb_user.this) == 0 && length(scaleway_mongodb_snapshot.this) == 0
    error_message = "No user and no snapshot by default"
  }
}

run "manual_snapshots" {
  command = plan

  variables {
    manual_snapshots = {
      before_upgrade = { name = "before-upgrade", expires_at = timeadd(timestamp(), "720h") }
      generated      = { expires_at = timeadd(timestamp(), "744h") }
    }
  }

  assert {
    condition     = length(scaleway_mongodb_snapshot.this) == 2 && scaleway_mongodb_snapshot.this["before_upgrade"].name == "before-upgrade"
    error_message = "Manual snapshots are created per key with their expiry"
  }
}

# ------------------------------------------------------------------------------
# Outputs (apply on the mock provider)
# ------------------------------------------------------------------------------
run "outputs_private_endpoint" {
  command = apply

  assert {
    condition     = output.private_endpoint != null && output.public_endpoint == null && output.connection_port == output.private_endpoint.port
    error_message = "A private-only instance exposes private_endpoint, no public_endpoint, and connects through the private port"
  }

  assert {
    condition     = output.instance_id == "fr-par/11111111-2222-3333-4444-555555555555" && output.users == {} && output.manual_snapshots == {}
    error_message = "instance_id comes from the instance; users and manual_snapshots are empty without users and snapshots"
  }
}

run "outputs_public_only" {
  command = apply

  variables {
    public_endpoint = true
    private_network = null
  }

  assert {
    condition     = output.private_endpoint == null && output.public_endpoint != null && output.connection_host == output.public_endpoint.dns_record && output.connection_port == output.public_endpoint.port
    error_message = "A public-only instance connects through the public endpoint"
  }

  expect_failures = [check.public_endpoint_enabled]
}

run "outputs_users_and_snapshots" {
  command = apply

  variables {
    users = {
      app = { name = "app_user" }
    }
    user_passwords = {
      app = "Abcdef1!xyz0123"
    }
    manual_snapshots = {
      keep = { name = "keep", expires_at = timeadd(timestamp(), "720h") }
    }
  }

  assert {
    condition     = output.users["app"].name == "app_user" && output.manual_snapshots["keep"].name == "keep" && !can(output.users["app"].password)
    error_message = "users and manual_snapshots outputs expose ids and names, never a password"
  }
}

# ------------------------------------------------------------------------------
# Rejected inputs (one run per validation)
# ------------------------------------------------------------------------------
run "rejects_bad_project_id" {
  command = plan

  variables {
    project_id = "1234"
  }

  expect_failures = [var.project_id]
}

run "rejects_bad_region" {
  command = plan

  variables {
    region = "paris"
  }

  expect_failures = [var.region]
}

run "rejects_bad_name" {
  command = plan

  variables {
    name = "my db"
  }

  expect_failures = [var.name]
}

run "rejects_bad_node_type" {
  command = plan

  variables {
    node_type = "MGDB PLAY2"
  }

  expect_failures = [var.node_type]
}

run "rejects_two_nodes" {
  command = plan

  variables {
    node_number = 2
  }

  expect_failures = [var.node_number]
}

run "rejects_patch_version" {
  command = plan

  variables {
    mongodb_version = "8.0.1"
  }

  expect_failures = [var.mongodb_version]
}

run "rejects_bad_restore_id" {
  command = plan

  variables {
    restore_from_snapshot_id = "snap"
  }

  expect_failures = [var.restore_from_snapshot_id]
}

run "rejects_bad_volume_type" {
  command = plan

  variables {
    volume = { type = "lssd" }
  }

  expect_failures = [var.volume]
}

run "rejects_volume_size_not_multiple_of_5" {
  command = plan

  variables {
    volume = { size_in_gb = 12 }
  }

  expect_failures = [var.volume]
}

run "rejects_tag_without_value" {
  command = plan

  variables {
    tags = ["prod"]
  }

  expect_failures = [var.tags]
}

run "rejects_tag_with_space" {
  command = plan

  variables {
    tags = ["env=my prod"]
  }

  expect_failures = [var.tags]
}

run "rejects_bad_admin_name" {
  command = plan

  variables {
    admin_user = { name = "my admin" }
  }

  expect_failures = [var.admin_user]
}

run "rejects_admin_password_version_zero" {
  command = plan

  variables {
    admin_user = { name = "admin", password_version = 0 }
  }

  expect_failures = [var.admin_user]
}

run "rejects_short_admin_password" {
  command = plan

  variables {
    admin_user_password = "Ab1!"
  }

  expect_failures = [var.admin_user_password]
}

run "rejects_admin_password_without_digit" {
  command = plan

  variables {
    admin_user_password = "Password!!Password!!"
  }

  expect_failures = [var.admin_user_password]
}

run "rejects_admin_password_too_long" {
  command = plan

  variables {
    admin_user_password = "Abcdef1!xyz0123Abcdef1!xyz0123Abcdef1!xyz0123Abcdef1!xyz0123Abcdef1!xyz0123"
  }

  expect_failures = [var.admin_user_password]
}

run "rejects_bad_private_network_id" {
  command = plan

  variables {
    private_network = { pn_id = "pn" }
  }

  expect_failures = [var.private_network]
}

run "rejects_schedule_frequency_zero" {
  command = plan

  variables {
    snapshot_schedule = { frequency_hours = 0 }
  }

  expect_failures = [var.snapshot_schedule]
}

run "rejects_schedule_retention_zero" {
  command = plan

  variables {
    snapshot_schedule = { retention_days = 0 }
  }

  expect_failures = [var.snapshot_schedule]
}

run "rejects_malformed_expiry" {
  command = plan

  variables {
    manual_snapshots = { s = { expires_at = "next year" } }
  }

  expect_failures = [var.manual_snapshots]
}

run "rejects_expiry_with_offset" {
  command = plan

  variables {
    manual_snapshots = { s = { expires_at = "2030-01-31T00:00:00+02:00" } }
  }

  expect_failures = [var.manual_snapshots]
}

run "rejects_bad_snapshot_name" {
  command = plan

  variables {
    manual_snapshots = { s = { name = "before upgrade", expires_at = "2030-01-31T00:00:00Z" } }
  }

  expect_failures = [var.manual_snapshots]
}

run "rejects_bad_user_name" {
  command = plan

  variables {
    users          = { app = { name = "app user" } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.users]
}

run "rejects_duplicate_user_names" {
  command = plan

  variables {
    users = {
      a = { name = "same" }
      b = { name = "same" }
    }
    user_passwords = {
      a = "Abcdef1!xyz0123"
      b = "Abcdef1!xyz0123"
    }
  }

  expect_failures = [var.users]
}

run "rejects_user_password_version_zero" {
  command = plan

  variables {
    users          = { app = { name = "app_user", password_version = 0 } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.users]
}

run "rejects_unknown_role" {
  command = plan

  variables {
    users          = { app = { name = "app_user", roles = [{ role = "owner", database_name = "app" }] } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.users]
}

run "rejects_role_with_both_targets" {
  command = plan

  variables {
    users          = { app = { name = "app_user", roles = [{ role = "read", database_name = "app", any_database = true }] } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.users]
}

run "rejects_role_without_target" {
  command = plan

  variables {
    users          = { app = { name = "app_user", roles = [{ role = "read" }] } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.users]
}

run "rejects_user_password_without_special_character" {
  command = plan

  variables {
    users          = { app = { name = "app_user" } }
    user_passwords = { app = "Passw0rdOnlyLetters" }
  }

  expect_failures = [var.user_passwords]
}

run "rejects_unknown_user_password_key" {
  command = plan

  variables {
    user_passwords = { ghost = "Abcdef1!xyz0123" }
  }

  expect_failures = [var.user_passwords]
}

# ------------------------------------------------------------------------------
# Preconditions
# ------------------------------------------------------------------------------
run "neither_version_nor_restore" {
  command = plan

  variables {
    mongodb_version = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "both_version_and_restore" {
  command = plan

  variables {
    restore_from_snapshot_id = "fr-par/99999999-2222-3333-4444-555555555555"
    admin_user               = null
    admin_user_password      = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "admin_user_without_password" {
  command = plan

  variables {
    admin_user_password = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "admin_password_without_user" {
  command = plan

  variables {
    admin_user = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "admin_user_with_restore" {
  command = plan

  variables {
    mongodb_version          = null
    restore_from_snapshot_id = "fr-par/99999999-2222-3333-4444-555555555555"
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "admin_user_required_without_restore" {
  command = plan

  variables {
    admin_user          = null
    admin_user_password = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "no_endpoint_requested" {
  command = plan

  variables {
    private_network = null
  }

  expect_failures = [scaleway_mongodb_instance.this]
}

run "snapshot_expiry_more_than_a_year_ahead" {
  command = plan

  variables {
    manual_snapshots = { far = { expires_at = timeadd(timestamp(), "17520h") } }
  }

  expect_failures = [scaleway_mongodb_snapshot.this["far"]]
}

run "user_without_password" {
  command = plan

  variables {
    users          = { app = { name = "app_user" } }
    user_passwords = {}
  }

  expect_failures = [scaleway_mongodb_user.this["app"]]
}

# ------------------------------------------------------------------------------
# Checks
# ------------------------------------------------------------------------------
run "check_public_endpoint_enabled_warns" {
  command = plan

  variables {
    public_endpoint = true
  }

  expect_failures = [check.public_endpoint_enabled]
}

run "check_snapshot_schedule_disabled_warns" {
  command = plan

  variables {
    snapshot_schedule = { enabled = false }
  }

  expect_failures = [check.snapshot_schedule_disabled]
}

run "check_manual_snapshot_expired_warns" {
  command = plan

  variables {
    manual_snapshots = { old = { expires_at = "2020-01-01T00:00:00Z" } }
  }

  expect_failures = [check.manual_snapshot_expired]
}

run "check_privileged_any_database_read_write" {
  command = plan

  variables {
    users          = { app = { name = "app_user", roles = [{ role = "read_write", any_database = true }] } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [check.users_any_database_privileged]
}

run "check_privileged_any_database_db_admin" {
  command = plan

  variables {
    users          = { app = { name = "app_user", roles = [{ role = "db_admin", any_database = true }] } }
    user_passwords = { app = "Abcdef1!xyz0123" }
  }

  expect_failures = [check.users_any_database_privileged]
}

run "no_check_warning_on_a_clean_configuration" {
  command = plan

  variables {
    manual_snapshots = { future = { expires_at = timeadd(timestamp(), "720h") } }
    users = {
      reader = { name = "reader", roles = [{ role = "read", any_database = true }] }
      writer = { name = "writer", roles = [{ role = "read_write", database_name = "app" }] }
    }
    user_passwords = {
      reader = "Abcdef1!xyz0123"
      writer = "Zyxwvu9#tsr4321"
    }
  }
}

# check.public_endpoint_matches_instance compares the input with the endpoint the
# provider keeps in state after creation. The mock provider recomputes that block
# from the configuration, so the STILL PUBLIC warning cannot be reproduced here;
# tests/integration/run.sh plans a public instance with public_endpoint = false
# against the real provider and requires the warning.
