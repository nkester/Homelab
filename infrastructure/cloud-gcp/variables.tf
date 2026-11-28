variable "gcp_project_id" {
  description = "Dedicated GCP Platform Project ID for shared homelab cloud edge and DR services"
  type        = string
}

variable "gcp_region" {
  description = "Default GCP region for regional homelab resources (e.g., future Feature 5.3 Velero DR storage)"
  type        = string
  default     = "us-east4"
}

variable "dns_zone_name" {
  description = "Resource name of the Google Cloud DNS Managed Zone"
  type        = string
  default     = "lab-nkester-com"
}

variable "dns_domain" {
  description = "Trailing-dot FQDN delegated from Squarespace to Google Cloud DNS for ACME DNS-01"
  type        = string
  default     = "lab.nkester.com."
}
