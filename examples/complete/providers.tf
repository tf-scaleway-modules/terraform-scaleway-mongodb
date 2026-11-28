# Credentials come from the environment (SCW_ACCESS_KEY, SCW_SECRET_KEY,
# SCW_DEFAULT_PROJECT_ID); Managed MongoDB exists in fr-par only.
provider "scaleway" {
  region = "fr-par"
}
