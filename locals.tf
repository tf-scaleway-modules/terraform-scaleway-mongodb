# Endpoint objects shared by the endpoint and connection outputs.
locals {
  private_endpoint = try({
    ips         = scaleway_mongodb_instance.this.private_network[0].ips
    port        = scaleway_mongodb_instance.this.private_network[0].port
    dns_records = scaleway_mongodb_instance.this.private_network[0].dns_records
  }, null)

  public_endpoint = try({
    port       = scaleway_mongodb_instance.this.public_network[0].port
    dns_record = scaleway_mongodb_instance.this.public_network[0].dns_record
  }, null)
}
