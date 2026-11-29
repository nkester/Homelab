output "gcp_project_id" {
  description = "Target GCP Platform Project ID"
  value       = var.gcp_project_id
}

output "dns_managed_zone_name" {
  description = "Cloud DNS Managed Zone name (used as hostedZoneName in cert-manager ClusterIssuer)"
  value       = google_dns_managed_zone.lab.name
}

output "lab_nameservers" {
  description = "Authoritative Google Cloud DNS nameservers to delegate under 'lab' NS records in Squarespace"
  value       = google_dns_managed_zone.lab.name_servers
}

output "cert_manager_service_account_email" {
  description = "GCP Service Account email bound to the lab.nkester.com Managed Zone"
  value       = google_service_account.cert_manager_dns01.email
}

output "gcp_clouddns_sa_key_base64" {
  description = "Single-line Base64-encoded GCP SA JSON key to store in GitLab CI/CD Variable GCP_CLOUDDNS_SA_KEY"
  value       = trimspace(google_service_account_key.cert_manager_dns01.private_key)
  sensitive   = true
}
