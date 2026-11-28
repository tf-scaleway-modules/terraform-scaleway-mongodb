# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║              COMPLETE EXAMPLE - SCALEWAY MONGODB MODULE                      ║
# ║                                                                              ║
# ║  Private and public endpoints, users with roles, snapshot schedule, tags     ║
# ║  and a manual snapshot. Every input of the module is used once.              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

variable "name" {
  description = "Name of the instance and of the Private Network (the integration runs use the prefix tfmod-mongodb-it)."
  type        = string
  default     = "mongodb-complete"
}

variable "admin_password" {
  description = "Password of the admin user. Pass it with TF_VAR_admin_password; it never lands in state or plan."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "app_password" {
  description = "Password of the application user. Pass it with TF_VAR_app_password."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "reader_password" {
  description = "Password of the read-only user. Pass it with TF_VAR_reader_password."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "snapshot_expires_at" {
  description = "Expiry of the manual snapshot, in UTC RFC 3339 such as 2027-06-30T00:00:00Z, at most one year ahead (the API refuses a later date). A fixed value keeps the plan stable."
  type        = string
}

resource "scaleway_vpc_private_network" "this" {
  name = var.name
  tags = ["purpose=module-test"]
}

module "mongodb" {
  source = "../.."

  project_id = null # provider default project
  region     = "fr-par"

  name            = var.name
  node_type       = "MGDB-PLAY2-NANO"
  node_number     = 1 # use 3 (replica set) in production
  mongodb_version = "8.0"
  tags            = ["purpose=module-test", "example=complete"]

  volume = {
    type       = "sbs_5k"
    size_in_gb = 5
  }

  admin_user          = { name = "admin", password_version = 1 }
  admin_user_password = var.admin_password

  # Both endpoints: private for applications, public for this example only.
  # MongoDB offers no IP allow-list, so the public endpoint relies on TLS and
  # the password; prefer public_endpoint = false in production.
  private_network = { pn_id = scaleway_vpc_private_network.this.id }
  public_endpoint = true

  snapshot_schedule = {
    enabled         = true
    frequency_hours = 12
    retention_days  = 14
  }

  users = {
    app = {
      name = "app"
      roles = [
        { role = "read_write", database_name = "app" },
        { role = "read", database_name = "logs" },
      ]
    }
    reader = {
      name             = "reader"
      password_version = 1
      roles            = [{ role = "read", any_database = true }]
    }
  }
  user_passwords = {
    app    = var.app_password
    reader = var.reader_password
  }

  manual_snapshots = {
    initial = {
      name       = "${var.name}-initial"
      expires_at = var.snapshot_expires_at
    }
  }
}
