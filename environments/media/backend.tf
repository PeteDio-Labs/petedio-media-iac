# State lives in the same FRESH MinIO as petedio-iac (LXC 221 / .221, bucket
# `tfstate`, versioning on) but under a SEPARATE key — `media/terraform.tfstate`
# — so the media stack's state is isolated from petedio-iac's homelab state.
#
# Locking: S3-native lockfile (use_lockfile, Terraform >= 1.10), the same as petedio-iac.
# A conditional PUT writes a .tflock object next to the state key, so a second apply fails
# instead of racing. Bucket versioning remains the recovery net. A local workdir needs a
# one-time `terraform init -reconfigure` after this setting lands.
#
# Credentials come from env vars AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
# (locally) or the runner's Vault-OIDC step in CI. Never put them inline here.

terraform {
  backend "s3" {
    bucket    = "tfstate"
    key       = "media/terraform.tfstate"
    endpoints = { s3 = "http://192.168.50.221:9000" }
    region    = "us-east-1" # MinIO ignores it; Terraform requires it

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    use_path_style              = true
    use_lockfile                = true # S3-native state lock
  }
}
