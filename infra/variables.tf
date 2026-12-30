variable "enable_deployment" {
  description = "Explicit opt-in only after a cost and assignment eligibility review."
  type        = bool
  default     = false
}

variable "region" {
  type    = string
  default = "ap-south-1"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+(-[a-z]+)?-[0-9]+$", var.region))
    error_message = "Use a valid AWS region name."
  }
}

variable "name" {
  type    = string
  default = "framelab"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.name))
    error_message = "Use a short lower-case AWS resource prefix."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
  validation {
    condition     = can(regex("^(10[.][0-9]{1,3}|172[.](1[6-9]|2[0-9]|3[01])|192[.]168)[.]0[.]0/16$", var.vpc_cidr)) && can(cidrnetmask(var.vpc_cidr))
    error_message = "Choose an unused private IPv4 /16."
  }
}

variable "app_ami" {
  description = "Trusted Linux AMI with Docker, Compose v2, AWS CLI, curl, Python 3 and cloud-init."
  type        = string
  default     = ""
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "enable_nat" {
  type    = bool
  default = false
}

variable "enable_bastion" {
  type    = bool
  default = false
}

variable "bastion_ami" {
  type    = string
  default = ""
}

variable "admin_cidr" {
  description = "Operator public IPv4 /32 for the optional bastion."
  type        = string
  default     = ""
}

variable "ssh_key_name" {
  description = "Existing EC2 public key pair name, never private key material."
  type        = string
  default     = ""
}

variable "allowed_https" {
  description = "Trusted client /32s or reviewed Cloudflare origin ranges."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for ip in var.allowed_https : try(cidrhost(ip, 0) == split("/", ip)[0] && can(cidrnetmask(ip)) && tonumber(split("/", ip)[1]) >= 8, false)])
    error_message = "Allow only explicit IPv4 ranges."
  }
}

variable "certificate_arn" {
  description = "Existing ACM certificate in the ALB region."
  type        = string
  default     = ""
}

variable "release_bucket" {
  description = "Private, same-region S3 bucket, using SSE-S3. No credentials here."
  type        = string
  default     = ""
}

variable "release_sha256" {
  description = "SHA-256 of the reviewed release tarball, including prebuilt images."
  type        = string
  default     = ""
}

variable "state_gib" {
  type    = number
  default = 12
  validation {
    condition     = floor(var.state_gib) == var.state_gib && var.state_gib >= 4 && var.state_gib <= 100
    error_message = "Choose 4â€“100 GiB."
  }
}

variable "account_id" {
  description = "Expected AWS account. The provider rejects a different account."
  type        = string
  default     = ""
}

variable "zones" {
  description = "Two distinct availability zones in the chosen region. Index zero holds persistent data."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
  validation {
    condition     = length(var.zones) == 2 && length(distinct(var.zones)) == 2
    error_message = "Choose exactly two different availability zones."
  }
}

variable "hostname" {
  description = "Exact DNS name accepted by the TLS listener."
  type        = string
  default     = ""
  validation {
    condition = var.hostname == "" || (length(var.hostname) <= 128 && length(split(".", var.hostname)) >= 2 && alltrue([
      for label in split(".", var.hostname) : can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", label))
    ]))
    error_message = "Use a lowercase DNS name without a wildcard, scheme or port."
  }
}
