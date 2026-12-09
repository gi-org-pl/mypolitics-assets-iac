terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # The bucket, the key and the KMS key below are created in gi-org-pl/aws-iac,
  # which names state keys after the repository.
  backend "s3" {
    bucket       = "mypolitics-infra"
    key          = "mypolitics-assets/terraform.tfstate"
    region       = var.aws_region
    use_lockfile = true
  }

  encryption {
    key_provider "aws_kms" "state" {
      kms_key_id = "alias/mypolitics-assets-iac-state-key"
      region     = var.aws_region
      key_spec   = "AES_256"
    }

    method "aes_gcm" "state" {
      keys = key_provider.aws_kms.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      ManagedBy  = "opentofu"
      Repository = var.github_repository
    }
  }
}

# CloudFront accepts certificates only from us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = {
      ManagedBy  = "opentofu"
      Repository = var.github_repository
    }
  }
}
