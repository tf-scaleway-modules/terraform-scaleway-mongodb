# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MODULE OUTPUTS                                  ║
# ║                                                                              ║
# ║  Outputs for the MongoDB instance, its endpoints, users and snapshots.       ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

output "project_id" {
  description = "The ID of the Scaleway project of the instance (the provider default project when the project_id input is null)."
  value       = scaleway_mongodb_instance.this.project_id
}

output "instance_id" {
  description = "The ID of the MongoDB instance."
  value       = scaleway_mongodb_instance.this.id
}

output "instance_region" {
  description = "The region where the MongoDB instance is deployed."
  value       = scaleway_mongodb_instance.this.region
}

output "instance_version" {
  description = "The MongoDB version of the instance."
  value       = scaleway_mongodb_instance.this.version
}

output "instance_certificate" {
  description = "The PEM-encoded public TLS certificate of the instance, to verify the connection (not a secret)."
  value       = scaleway_mongodb_instance.this.tls_certificate
}

output "private_endpoint" {
  description = "Private Network endpoint of the instance (ips, port, dns_records), null when it has none."
  value       = local.private_endpoint
}

output "public_endpoint" {
  description = "Public endpoint of the instance (port, dns_record), null when it has none."
  value       = local.public_endpoint
}

output "connection_host" {
  description = "DNS name of the endpoint to connect to: the private endpoint when there is one, else the public endpoint, else null. It has SRV and TXT records but no A record: use a mongodb+srv:// connection string with TLS."
  value       = try(local.private_endpoint.dns_records[0], local.public_endpoint.dns_record, null)
}

output "connection_port" {
  description = "TCP port of the endpoint of connection_host, null when the instance has no endpoint."
  value       = try(local.private_endpoint.port, local.public_endpoint.port, null)
}

output "users" {
  description = "Additional users by key: id and name. Passwords are never exposed."
  value = {
    for key, user in scaleway_mongodb_user.this : key => {
      id   = user.id
      name = user.name
    }
  }
}

output "manual_snapshots" {
  description = "Manual snapshots by key: id and name; the id can be given to restore_from_snapshot_id."
  value = {
    for key, snapshot in scaleway_mongodb_snapshot.this : key => {
      id   = snapshot.id
      name = snapshot.name
    }
  }
}
