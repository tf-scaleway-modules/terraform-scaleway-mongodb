# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MODULE VARIABLES                                ║
# ║                                                                              ║
# ║  Input contract of the module, grouped by theme.                             ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Project and location
# ==============================================================================

variable "project_id" {
  description = "Scaleway Project ID (UUID) in which the instance is created. `null` uses the default project of the provider configuration; the project actually used is exposed by the `project_id` output."
  type        = string
  default     = null

  validation {
    condition     = var.project_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.project_id))
    error_message = "Project ID must be a valid UUID format."
  }
}

variable "region" {
  description = "Region of the instance, for example `fr-par` (the only region where Managed MongoDB is available). `null` uses the region of the provider configuration."
  type        = string
  default     = null

  validation {
    condition     = var.region == null || can(regex("^[a-z]{2}-[a-z]{3}$", var.region))
    error_message = "region must look like fr-par."
  }
}

# ==============================================================================
# Instance
# ==============================================================================

variable "name" {
  description = "Name of the MongoDB instance."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]+$", var.name))
    error_message = "Name must contain only letters, digits, hyphens and underscores."
  }
}

variable "node_type" {
  description = "Node type of the instance, for example `MGDB-PLAY2-NANO` (list them with `scw mongodb node-type list`). Case is ignored by the provider."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]+$", var.node_type))
    error_message = "node_type must contain only letters, digits, hyphens and underscores."
  }
}

variable "node_number" {
  description = "Number of nodes: `1` (standalone, no redundancy) or `3` (replica set with high availability, recommended for production)."
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 3], var.node_number)
    error_message = "node_number must be 1 (standalone) or 3 (replica set)."
  }
}

variable "mongodb_version" {
  description = "MongoDB version as `major.minor`, for example `8.0` (list them with `scw mongodb version list`). Raising it upgrades the instance, possibly with a new instance ID (blue/green); users may then need a second apply. Exactly one of `mongodb_version` and `restore_from_snapshot_id` must be set; a restored instance takes the version of the snapshot."
  type        = string
  default     = null

  validation {
    condition     = var.mongodb_version == null || can(regex("^[0-9]+\\.[0-9]+$", var.mongodb_version))
    error_message = "mongodb_version must be major.minor, for example 8.0."
  }
}

variable "restore_from_snapshot_id" {
  description = "ID of a MongoDB snapshot (UUID, optionally prefixed by the region, `fr-par/<uuid>`) from which the instance is created; changing it replaces the instance. The restored instance keeps the data, users and passwords of the snapshot, so `admin_user`, `admin_user_password` and `mongodb_version` must be null."
  type        = string
  default     = null

  validation {
    condition     = var.restore_from_snapshot_id == null || can(regex("^([a-z]{2}-[a-z]{3}/)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.restore_from_snapshot_id))
    error_message = "restore_from_snapshot_id must be a UUID, optionally prefixed by the region (fr-par/uuid)."
  }
}

variable "volume" {
  description = "Storage volume: `type` is `sbs_5k` or `sbs_15k` (IOPS class) and `size_in_gb` a multiple of 5, at least 5; `null` lets the provider choose. The size can only grow."
  type = object({
    type       = optional(string, "sbs_5k")
    size_in_gb = optional(number)
  })
  default = {}

  validation {
    condition     = contains(["sbs_5k", "sbs_15k"], var.volume.type)
    error_message = "volume.type must be sbs_5k or sbs_15k."
  }

  validation {
    condition     = var.volume.size_in_gb == null || (var.volume.size_in_gb >= 5 && var.volume.size_in_gb % 5 == 0)
    error_message = "volume.size_in_gb must be a multiple of 5, at least 5."
  }
}

variable "tags" {
  description = "Tags of the instance, the only resource of the module that takes tags. Tags are `key=value` strings without whitespace; duplicates are removed."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for tag in var.tags : can(regex("^[^=[:space:]]+=[^[:space:]]*$", tag))])
    error_message = "Each tag must be a key=value string without whitespace."
  }
}

# ==============================================================================
# Admin user
# ==============================================================================

variable "admin_user" {
  description = "Initial admin user: `name` and `password_version` (default 1, increment it with a new `admin_user_password` to rotate). Required unless `restore_from_snapshot_id` is set, and then it must be null; must be set together with `admin_user_password`."
  type = object({
    name             = string
    password_version = optional(number, 1)
  })
  default = null

  validation {
    condition     = var.admin_user == null || can(regex("^[A-Za-z0-9_-]+$", var.admin_user.name))
    error_message = "admin_user.name must contain only letters, digits, hyphens and underscores."
  }

  validation {
    condition     = var.admin_user == null || (var.admin_user.password_version >= 1 && floor(var.admin_user.password_version) == var.admin_user.password_version)
    error_message = "password_version must be 1 or greater."
  }
}

variable "admin_user_password" {
  description = "Password of the initial admin user, sent through the write-only `password_wo` argument so it never lands in the state or the plan (OpenTofu/Terraform 1.11 or later). Provide it from an ephemeral source or `TF_VAR_admin_user_password`; bump `admin_user.password_version` to apply a new value. 12 to 63 characters with an uppercase letter, a lowercase letter, a digit and a special character."
  type        = string
  # DEVIATION(terraform-security): a secret input normally has no default; this one
  # is null because a restore from a snapshot (restore_from_snapshot_id) takes the
  # users and passwords of the snapshot and must not receive an admin password.
  default   = null
  sensitive = true
  ephemeral = true

  validation {
    condition = var.admin_user_password == null || (
      length(var.admin_user_password) >= 12 &&
      length(var.admin_user_password) <= 63 &&
      can(regex("[A-Z]", var.admin_user_password)) &&
      can(regex("[a-z]", var.admin_user_password)) &&
      can(regex("[0-9]", var.admin_user_password)) &&
      can(regex("[!@#$%^&*()_+\\-=\\[\\]{}|;:,.<>?]", var.admin_user_password))
    )
    error_message = "Password must be 12-63 characters with at least one uppercase, lowercase, digit, and special character."
  }
}

# ==============================================================================
# Network access
# ==============================================================================

variable "private_network" {
  description = "Private Network of the instance: `pn_id` is its UUID, optionally prefixed by the region (`fr-par/<uuid>`). `null` means no private endpoint, which requires `public_endpoint = true`."
  type = object({
    pn_id = string
  })
  default = null

  validation {
    condition     = var.private_network == null || can(regex("^([a-z]{2}-[a-z]{3}/)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.private_network.pn_id))
    error_message = "private_network.pn_id must be a UUID, optionally prefixed by the region (fr-par/uuid)."
  }
}

variable "public_endpoint" {
  description = "Exposes the instance on a public endpoint, alone or next to the private one. MongoDB offers no IP allow-list: the endpoint is protected by TLS and the password only. The provider applies it at creation only; changing it later does not change the instance (see the `public_endpoint_matches_instance` check)."
  type        = bool
  default     = false
}

# ==============================================================================
# Snapshots
# ==============================================================================

variable "snapshot_schedule" {
  description = "Automated snapshots: `enabled` (default true), `frequency_hours` (default 24) and `retention_days` (default 7), both whole numbers of 1 or more."
  type = object({
    enabled         = optional(bool, true)
    frequency_hours = optional(number, 24)
    retention_days  = optional(number, 7)
  })
  default = {}

  validation {
    condition = (
      var.snapshot_schedule.frequency_hours >= 1 && floor(var.snapshot_schedule.frequency_hours) == var.snapshot_schedule.frequency_hours &&
      var.snapshot_schedule.retention_days >= 1 && floor(var.snapshot_schedule.retention_days) == var.snapshot_schedule.retention_days
    )
    error_message = "snapshot_schedule.frequency_hours and retention_days must be 1 or greater."
  }
}

variable "manual_snapshots" {
  description = "Map of manual snapshots, keyed by a stable reference used for resource addressing (renaming a key recreates the snapshot). `expires_at` is mandatory, in UTC RFC 3339 (`2027-06-30T00:00:00Z`) and at most one year ahead; `name` is generated when null. Snapshots outlive the instance until they expire."
  type = map(object({
    name       = optional(string)
    expires_at = string
  }))
  default = {}

  validation {
    condition     = alltrue([for s in var.manual_snapshots : can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", s.expires_at)) && can(timecmp(s.expires_at, "2000-01-01T00:00:00Z"))])
    error_message = "manual_snapshots[*].expires_at must be a UTC RFC 3339 timestamp such as 2027-06-30T00:00:00Z."
  }

  validation {
    condition     = alltrue([for s in var.manual_snapshots : s.name == null || can(regex("^[A-Za-z0-9_-]+$", s.name))])
    error_message = "manual_snapshots[*].name must contain only letters, digits, hyphens and underscores."
  }
}

# ==============================================================================
# Additional users
# ==============================================================================

variable "users" {
  description = "Map of additional users, keyed by a stable reference used for resource addressing and for `user_passwords` (renaming a key recreates the user). `roles` give `read`, `read_write`, `db_admin` or `sync` on exactly one of `database_name` or `any_database = true`."
  type = map(object({
    name             = string
    password_version = optional(number, 1)
    roles = optional(list(object({
      role          = string
      database_name = optional(string)
      any_database  = optional(bool, false)
    })), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for u in var.users : can(regex("^[A-Za-z0-9_-]+$", u.name))])
    error_message = "users[*].name must contain only letters, digits, hyphens and underscores."
  }

  validation {
    condition     = length(distinct([for u in var.users : u.name])) == length(var.users)
    error_message = "users[*].name must be unique."
  }

  validation {
    condition     = alltrue([for u in var.users : u.password_version >= 1 && floor(u.password_version) == u.password_version])
    error_message = "password_version must be 1 or greater."
  }

  validation {
    condition     = alltrue(flatten([for u in var.users : [for r in u.roles : contains(["read", "read_write", "db_admin", "sync"], r.role)]]))
    error_message = "role must be one of read, read_write, db_admin, sync."
  }

  validation {
    condition     = alltrue(flatten([for u in var.users : [for r in u.roles : (r.database_name != null) != r.any_database]]))
    error_message = "Each role needs exactly one of database_name or any_database = true."
  }
}

variable "user_passwords" {
  description = "Passwords of the additional users, keyed like `users`, sent through the write-only `password_wo` argument so they never land in the state or the plan. Provide them from ephemeral sources or `TF_VAR_user_passwords`; bump `users[*].password_version` to apply a new value. Same complexity as `admin_user_password`."
  type        = map(string)
  # DEVIATION(terraform-security): a secret input normally has no default; an empty
  # map is the default because users is empty by default, and every key of users
  # must have a password (precondition on scaleway_mongodb_user.this).
  default   = {}
  sensitive = true
  ephemeral = true

  validation {
    condition = alltrue([
      for p in values(var.user_passwords) :
      length(p) >= 12 && length(p) <= 63 &&
      can(regex("[A-Z]", p)) && can(regex("[a-z]", p)) && can(regex("[0-9]", p)) &&
      can(regex("[!@#$%^&*()_+\\-=\\[\\]{}|;:,.<>?]", p))
    ])
    error_message = "User passwords must be 12-63 characters with at least one uppercase, lowercase, digit, and special character."
  }

  validation {
    condition     = alltrue([for k in keys(var.user_passwords) : contains(keys(var.users), k)])
    error_message = "user_passwords keys must be keys of users."
  }
}
