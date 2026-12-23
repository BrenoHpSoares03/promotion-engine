resource "aws_db_subnet_group" "promotion" {
  name       = local.name
  subnet_ids = [for subnet in aws_subnet.private : subnet.id]
}

resource "aws_db_parameter_group" "promotion" {
  name   = "${local.name}-postgres18"
  family = "postgres18"
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
  parameter {
    name  = "log_min_duration_statement"
    value = "1000"
  }
}

resource "aws_db_instance" "promotion" {
  # checkov:skip=CKV_AWS_161:IAM tokens last 15 minutes and the pool opens connections all day. Each process has its own password.
  identifier     = local.name
  engine         = "postgres"
  engine_version = "18"
  instance_class = "db.m7g.large"
  db_name        = "promotion_engine"

  # The owner of the tables, which only migrations use. AWS creates and rotates its password.
  username                      = "promotion"
  manage_master_user_password   = true
  master_user_secret_kms_key_id = aws_kms_key.promotion.arn

  # A commit waits for a copy in another zone, so losing a zone loses no reservation.
  multi_az                  = true
  backup_retention_period   = 35
  copy_tags_to_snapshot     = true
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.name}-final"

  storage_type          = "gp3"
  allocated_storage     = 100
  max_allocated_storage = 1000
  storage_encrypted     = true
  kms_key_id            = aws_kms_key.promotion.arn

  db_subnet_group_name   = aws_db_subnet_group.promotion.name
  vpc_security_group_ids = [local.groups.database]
  parameter_group_name   = aws_db_parameter_group.promotion.name
  publicly_accessible    = false

  auto_minor_version_upgrade      = true
  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]
  performance_insights_enabled    = true
  performance_insights_kms_key_id = aws_kms_key.promotion.arn
  monitoring_interval             = 30
  monitoring_role_arn             = aws_iam_role.database_monitoring.arn
}
