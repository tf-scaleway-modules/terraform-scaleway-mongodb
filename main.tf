# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                         MONGODB INSTANCE RESOURCES                           ║
# ║                                                                              ║
# ║  One instance, its additional users and its manual snapshots.                ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

resource "scaleway_mongodb_instance" "this" {
  name        = var.name
  node_type   = var.node_type
  node_number = var.node_number
  version     = var.mongodb_version
  project_id  = var.project_id
  region      = var.region
  tags        = distinct(var.tags)

  volume_type       = var.volume.type
  volume_size_in_gb = var.volume.size_in_gb

  # The admin password only goes through the write-only argument, never `password`.
  user_name           = try(var.admin_user.name, null)
  password_wo         = var.admin_user_password
  password_wo_version = try(var.admin_user.password_version, null)

  snapshot_id = var.restore_from_snapshot_id

  # Always sent, so that the values the server returns cause no diff.
  is_snapshot_schedule_enabled      = var.snapshot_schedule.enabled
  snapshot_schedule_frequency_hours = var.snapshot_schedule.frequency_hours
  snapshot_schedule_retention_days  = var.snapshot_schedule.retention_days

  dynamic "private_network" {
    for_each = var.private_network == null ? [] : [var.private_network]

    content {
      pn_id = private_network.value.pn_id
    }
  }

  # Without any endpoint block the provider creates a public one: the preconditions
  # below refuse that case unless public_endpoint is set on purpose.
  dynamic "public_network" {
    for_each = var.public_endpoint ? [1] : []

    content {}
  }

  lifecycle {
    precondition {
      condition     = (var.mongodb_version == null) != (var.restore_from_snapshot_id == null)
      error_message = "Set exactly one of mongodb_version or restore_from_snapshot_id."
    }

    precondition {
      condition     = (var.admin_user == null) == (var.admin_user_password == null)
      error_message = "admin_user and admin_user_password must be set together, or both be null."
    }

    precondition {
      condition     = var.restore_from_snapshot_id == null || var.admin_user == null
      error_message = "admin_user, admin_user_password and mongodb_version cannot be set with restore_from_snapshot_id."
    }

    precondition {
      condition     = var.restore_from_snapshot_id != null || var.admin_user != null
      error_message = "admin_user and admin_user_password are required unless restore_from_snapshot_id is set."
    }

    precondition {
      condition     = var.private_network != null || var.public_endpoint
      error_message = "attach a private network or set public_endpoint = true."
    }
  }
}

# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                               USER RESOURCES                                 ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

resource "scaleway_mongodb_user" "this" {
  for_each = var.users

  instance_id         = scaleway_mongodb_instance.this.id
  name                = each.value.name
  password_wo         = var.user_passwords[each.key]
  password_wo_version = each.value.password_version
  region              = var.region

  dynamic "roles" {
    for_each = each.value.roles

    content {
      role          = roles.value.role
      database_name = roles.value.database_name
      any_database  = roles.value.any_database
    }
  }

  lifecycle {
    precondition {
      condition     = contains(keys(var.user_passwords), each.key)
      error_message = "Every key of users needs a password in user_passwords."
    }
  }
}

# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                             SNAPSHOT RESOURCES                               ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

resource "scaleway_mongodb_snapshot" "this" {
  for_each = var.manual_snapshots

  instance_id = scaleway_mongodb_instance.this.id
  name        = each.value.name
  expires_at  = each.value.expires_at
  region      = var.region

  lifecycle {
    # The API refuses an expiry more than one year ahead; fail at plan time.
    precondition {
      condition     = timecmp(each.value.expires_at, timeadd(plantimestamp(), "8760h")) <= 0
      error_message = "manual_snapshots[*].expires_at must be within one year from now: the API refuses a later expiry."
    }
  }

  # A snapshot puts the instance in a transient state ("snapshotting") in which
  # the API refuses user creation: create the users first.
  depends_on = [scaleway_mongodb_user.this]
}
