output "instance_id" {
  description = "ID of the MongoDB instance."
  value       = module.mongodb.instance_id
}

output "connection_host" {
  description = "Private DNS name to connect to."
  value       = module.mongodb.connection_host
}

output "connection_port" {
  description = "TCP port to connect to."
  value       = module.mongodb.connection_port
}
