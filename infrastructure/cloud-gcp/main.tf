terraform {
  # GitLab-managed HTTP OpenTofu State Backend (state: homelab-cloud-gcp)
  # Decoupled from bare-metal homelab-bootstrap state to preserve DR independence
  backend "http" {}

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.9"
    }
  }
}

# ==============================================================================
# Provider Configuration (Split Bootstrap vs. Quota-Bound ADC)
# ==============================================================================

# 1. Bootstrap provider (no user_project_override) enables core APIs on a fresh
#    GCP project before Service Usage quota checks are active in ADC.
provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_region
}

# 2. Quota-bound provider routes billing and rate limits explicitly through
#    var.gcp_project_id without mutating global ~/.config/gcloud ADC state.
provider "google" {
  alias                 = "quota"
  project               = var.gcp_project_id
  region                = var.gcp_region
  billing_project       = var.gcp_project_id
  user_project_override = true
}

# ==============================================================================
# Core GCP API Enablement
# ==============================================================================

locals {
  enabled_apis = toset([
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "iam.googleapis.com",
    "dns.googleapis.com",
  ])
}

resource "google_project_service" "core_apis" {
  for_each           = local.enabled_apis
  project            = var.gcp_project_id
  service            = each.value
  disable_on_destroy = false
}

resource "time_sleep" "wait_for_apis" {
  depends_on      = [google_project_service.core_apis]
  create_duration = "15s"
}

# ==============================================================================
# Feature 4.2: Cloud DNS Subzone (lab.nkester.com.) & Least-Privilege DNS-01 IAM
# ==============================================================================

resource "google_dns_managed_zone" "lab" {
  provider    = google.quota
  name        = var.dns_zone_name
  dns_name    = var.dns_domain
  description = "Homelab Kubernetes enclave ACME DNS-01 subzone (delegated from Squarespace)"
  visibility  = "public"

  dnssec_config {
    state = "off"
  }

  labels = {
    env        = "homelab"
    layer      = "cloud-edge"
    managed-by = "opentofu"
  }

  depends_on = [time_sleep.wait_for_apis]
}

# Zone-apex A record mapping lab.nkester.com directly to the private RFC 1918
# Cilium L2 Gateway VIP (10.10.10.18) for the LAN-only Forecastle launchpad
# (RFC 4592: wildcard *.lab.nkester.com. does not match the zone apex).
resource "google_dns_record_set" "lab_apex" {
  provider     = google.quota
  name         = var.dns_domain
  managed_zone = google_dns_managed_zone.lab.name
  type         = "A"
  ttl          = 300
  rrdatas      = [var.ingress_vip]
}

# Wildcard A record mapping *.lab.nkester.com to the private RFC 1918 Cilium L2
# Ingress VIP (10.10.10.18), enabling zero-config resolution across VLAN 1 Wi-Fi
# (including mobile DoH / Private DNS clients) and VLAN 10 Ethernet while
# remaining non-routable from the external WAN.
resource "google_dns_record_set" "lab_wildcard" {
  provider     = google.quota
  name         = "*.${var.dns_domain}"
  managed_zone = google_dns_managed_zone.lab.name
  type         = "A"
  ttl          = 300
  rrdatas      = [var.ingress_vip]
}

# Wildcard A record mapping *.fn.lab.nkester.com to Knative Kourier VIP
# (10.10.10.17), replacing the legacy *.kester.lab placeholder.
resource "google_dns_record_set" "knative_wildcard" {
  provider     = google.quota
  name         = "*.fn.${var.dns_domain}"
  managed_zone = google_dns_managed_zone.lab.name
  type         = "A"
  ttl          = 300
  rrdatas      = [var.kourier_vip]
}

resource "google_service_account" "cert_manager_dns01" {
  provider     = google.quota
  account_id   = "cert-manager-dns01"
  display_name = "Homelab cert-manager ACME DNS-01 Solver"
  description  = "Least-privilege SA for cert-manager to manage _acme-challenge TXT records in lab.nkester.com"

  depends_on = [time_sleep.wait_for_apis]
}

# Project-level custom role granting ONLY managedZones.list (required by
# cert-manager's cloudDNS solver to resolve zone metadata without granting
# read/write access to any future DNS zones in this project).
resource "google_project_iam_custom_role" "dns_zone_lister" {
  provider    = google.quota
  role_id     = "certManagerDnsZoneLister"
  title       = "cert-manager Cloud DNS Zone Lister"
  description = "Allows listing Cloud DNS managed zones so cert-manager can map hostedZoneName"
  stage       = "GA"

  permissions = [
    "dns.managedZones.list",
  ]

  depends_on = [time_sleep.wait_for_apis]
}

resource "google_project_iam_member" "cert_manager_zone_lister" {
  provider = google.quota
  project  = var.gcp_project_id
  role     = google_project_iam_custom_role.dns_zone_lister.id
  member   = "serviceAccount:${google_service_account.cert_manager_dns01.email}"
}

# Resource-scoped IAM binding: grants DNS Administrator strictly on the
# lab-nkester-com Managed Zone (zero write blast radius outside lab.nkester.com).
resource "google_dns_managed_zone_iam_member" "cert_manager_zone_admin" {
  provider     = google.quota
  project      = google_dns_managed_zone.lab.project
  managed_zone = google_dns_managed_zone.lab.name
  role         = "roles/dns.admin"
  member       = "serviceAccount:${google_service_account.cert_manager_dns01.email}"
}

resource "google_service_account_key" "cert_manager_dns01" {
  provider           = google.quota
  service_account_id = google_service_account.cert_manager_dns01.name
}
