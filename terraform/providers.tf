terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

locals {
  # The AWS Emulator writes fresh credentials and a CA certificate here on every start.
  emulator_url = "https://127.0.0.1:9297"
  emulator_dir = pathexpand("~/.aws/emulator/9297")
}

provider "aws" {
  region = var.region

  # Every resource this provider creates carries the Project tag.
  default_tags {
    tags = {
      Project = "barakat-2026-capstone"
    }
  }

  # Rehearsal settings: all null (unset) when use_emulator = false, so the
  # provider behaves exactly as normal against real AWS.
  custom_ca_bundle            = var.use_emulator ? "${local.emulator_dir}/ca.pem" : null
  shared_credentials_files    = var.use_emulator ? ["${local.emulator_dir}/emulator_credentials"] : null
  skip_credentials_validation = var.use_emulator ? true : null
  skip_metadata_api_check     = var.use_emulator ? true : null
  skip_region_validation      = var.use_emulator ? true : null

  dynamic "endpoints" {
    for_each = var.use_emulator ? [local.emulator_url] : []
    content {
      ec2            = endpoints.value
      eks            = endpoints.value
      ecr            = endpoints.value
      elasticache    = endpoints.value
      iam            = endpoints.value
      secretsmanager = endpoints.value
      sts            = endpoints.value
    }
  }
}
