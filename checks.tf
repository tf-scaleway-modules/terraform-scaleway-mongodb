# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              PLAN-TIME CHECKS                                ║
# ║                                                                              ║
# ║  Warnings for legal but risky configurations. They never block the plan.     ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

check "public_endpoint_enabled" {
  assert {
    condition     = !var.public_endpoint
    error_message = "public_endpoint exposes the instance on the Internet and MongoDB offers no IP allow-list: protection is TLS and the password only. Prefer a private network."
  }
}

# The provider applies the public endpoint at creation only.
check "public_endpoint_matches_instance" {
  assert {
    condition     = var.public_endpoint == (length(scaleway_mongodb_instance.this.public_network) > 0)
    error_message = var.public_endpoint ? "The instance has no public endpoint and the provider cannot add one: replace the instance to expose it publicly." : "The instance is STILL PUBLIC: public_endpoint = false does not close the endpoint of an existing instance. Replace the instance (tofu apply -replace=<module>.scaleway_mongodb_instance.this) to remove the public endpoint."
  }
}

check "snapshot_schedule_disabled" {
  assert {
    condition     = var.snapshot_schedule.enabled
    error_message = "Automated snapshots are disabled: only manual_snapshots protect the data."
  }
}

# The service deletes an expired snapshot and the provider would recreate it.
check "manual_snapshot_expired" {
  assert {
    condition     = alltrue([for s in var.manual_snapshots : timecmp(s.expires_at, plantimestamp()) > 0])
    error_message = "A manual snapshot expires in the past: the service deletes it and the next apply recreates it."
  }
}

check "users_any_database_privileged" {
  assert {
    condition = !anytrue(flatten([
      for u in var.users : [
        for r in u.roles : r.any_database && contains(["db_admin", "read_write"], r.role)
      ]
    ]))
    error_message = "A user has db_admin or read_write on any_database: it can write to every database of the instance. Grant the role on named databases instead."
  }
}
