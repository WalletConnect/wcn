terraform {
  required_version = ">= 1.12"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    cloudinit = {
      source  = "hashicorp/cloudinit"
      version = "~> 2.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
    sops = {
      source  = "carlpett/sops"
      version = "~> 1.3"
    }
  }
}

variable "cloudflare_wcf_api_token" {
  type      = string
  sensitive = true
  ephemeral = true
}

locals {
  aws_tags = {
    Application = "wcn"
  }
}

provider "aws" {
  region = "eu-central-1"
  default_tags {
    tags = local.aws_tags
  }
}

provider "aws" {
  region = "eu-central-1"
  alias  = "eu"
  default_tags {
    tags = local.aws_tags
  }
}

provider "cloudflare" {
  api_token = var.cloudflare_wcf_api_token
}

provider "sops" {}

module "sops-encryption-key" {
  source = "../modules/sops-encryption-key"
}

module "admin-key-eu" {
  source = "../modules/admin-key"
  providers = {
    aws = aws.eu
  }
}

resource "aws_route53_zone" "this" {
  name = "testnet.walletconnect.network"
}

resource "cloudflare_dns_record" "ns_delegation" {
  count   = 4
  zone_id = "a97af2cd2fd2da7a93413e455ed47f2c"
  name    = aws_route53_zone.this.name
  content = aws_route53_zone.this.name_servers[count.index]
  type    = "NS"
  ttl     = 1
}

locals {
  db_config = {
    image     = "ghcr.io/walletconnect/wcn-db:251113.0"
    cpu_cores = 2
    cpu_arch  = "x86"
    memory    = 4
    disk      = 50
  }

  node_config = {
    image     = "ghcr.io/walletconnect/wcn-node:251113.0"
    cpu_cores = 1
    memory    = 2
  }

  # Canary: one node per operator runs the latest version.
  node_config_latest = merge(local.node_config, {
    image = "ghcr.io/walletconnect/wcn-node:261110.0"
  })

  prometheus_config = {
    image     = "docker.io/prom/prometheus:v3.7.3"
    cpu_burst = true
    cpu_cores = 2
    memory    = 4
    disk      = 20

    prom2parquet_image = "ghcr.io/walletconnect/prom2parquet:sha-0cd5c42"
    s3_bucket          = "walletconnect.data-lake.staging"
    s3_metrics_prefix  = "wcn/testnet"
  }

  grafana_config = {
    image     = "docker.io/grafana/grafana:12.3"
    cpu_burst = true
    cpu_cores = 2
    memory    = 1
    disk      = 5

    prometheus_regions = ["eu"]
  }

  eu_operators = {
    wallet-connect = {
      vpc_cidr_octet = 105 # 10.105.0.0/16
      db             = local.db_config
      nodes = [
        local.node_config_latest,
        local.node_config,
      ]
      prometheus   = local.prometheus_config
      grafana      = local.grafana_config
      route53_zone = aws_route53_zone.this
    }

    operator-a = {
      vpc_cidr_octet = 0 # 10.0.0.0/16
      db             = local.db_config
      nodes = [
        local.node_config_latest,
        local.node_config,
      ]
    }

    operator-b = {
      vpc_cidr_octet = 0 # 10.0.0.0/16
      db             = local.db_config
      nodes = [
        local.node_config_latest,
        local.node_config,
      ]
    }

    operator-c = {
      vpc_cidr_octet = 0 # 10.0.0.0/16
      db             = local.db_config
      nodes = [
        local.node_config_latest,
        local.node_config,
      ]
    }

    operator-d = {
      vpc_cidr_octet = 0 # 10.0.0.0/16
      db             = local.db_config
      nodes = [
        local.node_config_latest,
        local.node_config,
      ]
      create_ec2_instance_connect_endpoint = false
    }

    # Uncomment to deploy an extra operator and test migrations.
    # The SOPS file for this operator already exists.

    # operator-e = {
    #   vpc_cidr_octet = 0 # 10.0.0.0/16
    #   db             = local.db_config
    #   nodes = [
    #     local.node_config,
    #     local.node_config,
    #   ]
    # }
  }
}

module "eu-central-1" {
  source   = "../modules/node-operator"
  for_each = local.eu_operators

  config = merge(each.value, {
    name           = each.key
    sops_file_path = "${path.module}/sops/${each.key}.json"
  })

  providers = {
    aws = aws.eu
  }
}

output "sops-encryption-key-arn" {
  value = module.sops-encryption-key.arn
}
