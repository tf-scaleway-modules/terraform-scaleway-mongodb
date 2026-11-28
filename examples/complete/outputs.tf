output "instance_id" {
  description = "ID of the MongoDB instance."
  value       = module.mongodb.instance_id
}

output "instance_version" {
  description = "MongoDB version of the instance."
  value       = module.mongodb.instance_version
}

output "instance_certificate" {
  description = "Public TLS certificate of the instance."
  value       = module.mongodb.instance_certificate
}

output "private_endpoint" {
  description = "Private Network endpoint."
  value       = module.mongodb.private_endpoint
}

output "public_endpoint" {
  description = "Public endpoint."
  value       = module.mongodb.public_endpoint
}

output "connection_host" {
  description = "DNS name to connect to."
  value       = module.mongodb.connection_host
}

output "connection_port" {
  description = "TCP port to connect to."
  value       = module.mongodb.connection_port
}

output "users" {
  description = "Additional users by key."
  value       = module.mongodb.users
}

output "manual_snapshots" {
  description = "Manual snapshots by key."
  value       = module.mongodb.manual_snapshots
}
