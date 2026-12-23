# A design for AWS. It is validated and tested, but it was never deployed.

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "promotion-engine" }
  }
}

data "aws_caller_identity" "current" {}

locals {
  name    = "promotion"
  account = data.aws_caller_identity.current.account_id
}

# One key for the data at rest: database, events, jobs, secrets, images and logs.
resource "aws_kms_key" "promotion" {
  description         = "Encrypts the promotions"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountDecidesThroughIam"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "LogsOfTheEngine"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.region}.amazonaws.com" }
        Action    = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
        Resource  = "*"
        Condition = {
          ArnLike = { "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.region}:${local.account}:log-group:/promotion/*" }
        }
      },
    ]
  })
}
