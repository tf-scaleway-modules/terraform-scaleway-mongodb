# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║              MINIMAL EXAMPLE - SCALEWAY MONGODB MODULE                       ║
# ║                                                                              ║
# ║  One standalone instance on a Private Network, no public endpoint.           ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

variable "admin_password" {
  description = "Password of the admin user (12-63 characters with an uppercase letter, a lowercase letter, a digit and a special character). Pass it with TF_VAR_admin_password or an ephemeral source; it never lands in state or plan."
  type        = string
  sensitive   = true
  ephemeral   = true
}

resource "scaleway_vpc_private_network" "this" {
  name = "mongodb-minimal"
}

module "mongodb" {
  source = "../.."

  name            = "mongodb-minimal"
  node_type       = "MGDB-PLAY2-NANO"
  mongodb_version = "8.0"

  admin_user          = { name = "admin" }
  admin_user_password = var.admin_password

  # Private by default: no public endpoint unless public_endpoint = true.
  private_network = { pn_id = scaleway_vpc_private_network.this.id }
}
