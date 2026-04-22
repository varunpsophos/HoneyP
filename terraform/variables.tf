variable "region" {
  type        = string
  description = "AWS region for honeypot VPC"
  default     = "us-east-1"
}

variable "name_prefix" {
  type        = string
  description = "Prefix for resource names"
  default     = "honeypot"
}

variable "vpc_cidr" {
  type        = string
  description = "Dedicated honeypot VPC CIDR — must not overlap corp networks for peering mistakes"
  default     = "10.50.0.0/16"
}

variable "public_subnet_cidr" {
  type        = string
  default     = "10.50.1.0/24"
}

variable "ingress_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to hit honeypot ports (use 0.0.0.0/0 for internet-wide scanners — consider WAF/IP allowlists)"
  default     = ["0.0.0.0/0"]
}

variable "siem_cidr" {
  type        = string
  description = "CIDR of syslog/SIEM receiver (Sophos forwarder or central collector)"
}

variable "unrestricted_egress_cidrs" {
  type        = list(string)
  description = "TEMP: set to [] and add specific egress rules when template is hardened"
  default     = ["0.0.0.0/0"]
}

variable "tags" {
  type        = map(string)
  description = "Additional tags for all resources"
  default     = {}
}
