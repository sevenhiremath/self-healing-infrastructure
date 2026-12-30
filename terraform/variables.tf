variable "aws_region" {
  description = "AWS region to deploy infrastructure"
  type        = string
  default     = "ap-south-1"
}

variable "client_cidr" {
  description = "Trusted IPv4 CIDR allowed to reach the HTTP lab"
  type        = string
  validation {
    condition     = can(cidrnetmask(var.client_cidr)) && try(tonumber(split("/", var.client_cidr)[1]) >= 24, false)
    error_message = "Use a trusted IPv4 network of /24 or smaller."
  }
}
variable "ami_id" {
  description = "Reviewed Amazon Linux 2023 x86_64 AMI in the selected region"
  type        = string
  validation {
    condition     = can(regex("^ami-[0-9a-f]{17}$", var.ami_id))
    error_message = "Supply a regional AMI ID."
  }
}
variable "max_instances" {
  description = "Upper bound for CPU scaling"
  type        = number
  default     = 3
  validation {
    condition     = contains([2, 3, 4], var.max_instances)
    error_message = "Choose 2, 3 or 4."
  }
}
variable "release_version" {
  description = "Existing numbered launch template version for rollback"
  type        = number
  default     = null
  validation {
    condition     = var.release_version == null ? true : var.release_version >= 1 && floor(var.release_version) == var.release_version
    error_message = "Use a positive whole version number."
  }
}
variable "alert_email" {
  description = "Optional recipient who must confirm the SNS subscription"
  type        = string
  default     = null
}
