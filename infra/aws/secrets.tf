locals {
  users = ["promotion_api", "promotion_worker", "promotion_publisher", "promotion_reporter", "promotion_monitor"]
  # The certificate of RDS, which is in the image, so that nothing can pretend to be the database.
  database_tls = "sslmode=verify-full&sslrootcert=/app/config/ca/rds-${var.region}.pem"
  # Raise this to give every user a new password. Then run the migration task, and restart the services.
  passwords_version = 1
}

# Ephemeral and write-only values never reach the state file or the plan.
ephemeral "random_password" "user" {
  for_each = toset(local.users)
  length   = 40
  special  = false
}

resource "aws_secretsmanager_secret" "database_url" {
  # checkov:skip=CKV2_AWS_57:Rotated by raising passwords_version, because the migration task must also change the user.
  for_each   = toset(local.users)
  name       = "promotion/database-url/${each.key}"
  kms_key_id = aws_kms_key.promotion.arn
}

resource "aws_secretsmanager_secret_version" "database_url" {
  for_each                 = toset(local.users)
  secret_id                = aws_secretsmanager_secret.database_url[each.key].id
  secret_string_wo_version = local.passwords_version
  secret_string_wo = join("", [
    "postgres://${each.key}:${local.saved_passwords[each.key]}",
    "@${aws_db_instance.promotion.endpoint}/${aws_db_instance.promotion.db_name}?${local.database_tls}",
  ])
}

# The migration task gives the users these passwords. They are read back from here for the addresses above, so both agree
# even if the first apply stopped in the middle and the next one generated other passwords.
resource "aws_secretsmanager_secret" "role_passwords" {
  # checkov:skip=CKV2_AWS_57:Rotated by raising passwords_version, because the migration task must also change the user.
  name       = "promotion/role-passwords"
  kms_key_id = aws_kms_key.promotion.arn
}

resource "aws_secretsmanager_secret_version" "role_passwords" {
  secret_id                = aws_secretsmanager_secret.role_passwords.id
  secret_string_wo_version = local.passwords_version
  secret_string_wo         = jsonencode({ for user in local.users : user => ephemeral.random_password.user[user].result })
}

ephemeral "aws_secretsmanager_secret_version" "role_passwords" {
  secret_id  = aws_secretsmanager_secret.role_passwords.id
  version_id = aws_secretsmanager_secret_version.role_passwords.version_id
}

locals {
  saved_passwords = jsondecode(ephemeral.aws_secretsmanager_secret_version.role_passwords.secret_string)
}

# What only the API knows: the key that signs its cookies, and the password of the screen.
ephemeral "random_password" "api" {
  for_each = toset(["secret-key-base", "admin-password"])
  length   = 64
  special  = false
}

resource "aws_secretsmanager_secret" "api" {
  # checkov:skip=CKV2_AWS_57:Rotated by raising passwords_version, and restarting the API.
  for_each   = toset(["secret-key-base", "admin-password"])
  name       = "promotion/${each.key}"
  kms_key_id = aws_kms_key.promotion.arn
}

resource "aws_secretsmanager_secret_version" "api" {
  for_each                 = aws_secretsmanager_secret.api
  secret_id                = each.value.id
  secret_string_wo_version = local.passwords_version
  secret_string_wo         = ephemeral.random_password.api[each.key].result
}
