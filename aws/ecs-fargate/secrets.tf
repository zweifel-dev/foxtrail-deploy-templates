# Two Secrets Manager secrets:
#   <name>/generated  every value Terraform generates (the passwords, the
#                     session secret, DevLake's encryption secret and the
#                     database URLs). They are also in the Terraform state:
#                     keep the state in a protected remote backend.
#   <name>/provided   an empty shell for the two values you bring, the
#                     license key and the GitHub App's private key. Terraform
#                     never sees them; the put_secrets output prints the
#                     command that sets them from license.key and github-app.pem.

resource "random_password" "session_secret" {
  length  = 64
  special = false
}

resource "random_password" "initial_admin" {
  length  = 32
  special = false
}

resource "random_password" "foxtrail_db" {
  length  = 32
  special = false
}

resource "random_password" "devlake_db" {
  length  = 32
  special = false
}

# DevLake encrypts the tool tokens it stores with this: never change it.
resource "random_password" "devlake_encryption" {
  length  = 128
  special = false
  lower   = false
  numeric = false
  upper   = true
}

locals {
  database_host = aws_db_instance.this.address

  generated_secret = {
    # Foxtrail
    FOXTRAIL_DATABASE_URL           = "postgresql://foxtrail:${random_password.foxtrail_db.result}@${local.database_host}:5432/foxtrail?sslmode=require"
    FOXTRAIL_SESSION_SECRET         = random_password.session_secret.result
    FOXTRAIL_INITIAL_ADMIN_PASSWORD = random_password.initial_admin.result
    # database-init (database/create.sql)
    DATABASE_ADMIN_URL   = "postgresql://${var.database_admin_user}:${random_password.database_admin.result}@${local.database_host}:5432/postgres?sslmode=require"
    FOXTRAIL_DB_PASSWORD = random_password.foxtrail_db.result
    DEVLAKE_DB_PASSWORD  = random_password.devlake_db.result
    # DevLake
    DB_URL            = "postgres://foxtrail_devlake:${random_password.devlake_db.result}@${local.database_host}:5432/foxtrail?sslmode=require&search_path=devlake"
    ENCRYPTION_SECRET = random_password.devlake_encryption.result
  }
}

resource "aws_secretsmanager_secret" "generated" {
  name                    = "${var.name}/generated"
  description             = "Foxtrail: values Terraform generated (passwords, session secret, DevLake encryption secret, database URLs)."
  recovery_window_in_days = 7
  tags                    = var.tags
}

resource "aws_secretsmanager_secret_version" "generated" {
  secret_id     = aws_secretsmanager_secret.generated.id
  secret_string = jsonencode(local.generated_secret)
}

# No version: you put the value (README step 3).
resource "aws_secretsmanager_secret" "provided" {
  name                    = "${var.name}/provided"
  description             = "Foxtrail: FOXTRAIL_LICENSE_KEY and FOXTRAIL_GITHUB_APP_PRIVATE_KEY, put by you."
  recovery_window_in_days = 7
  tags                    = var.tags
}
