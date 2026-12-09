# ADR-0012: Hybrid Cloud DNS-01 Wildcard TLS Strategy & Ingress NGINX Retirement Plan

* **Status:** Accepted (NGINX Retirement Fulfilled by [ADR-0014](./0014-cilium-gateway-api-wireguard-and-forecastle-portal.md))
* **Date:** 2026-11-29
* **Author:** Neil Kester

## 1. Context
Feature 4.2 (`Ingress & cert-manager`) requires automated Let's Encrypt TLS certificate lifecycle management and external HTTPS routing across the bare-metal cluster. Pre-flight supply-chain and network audits uncovered three constraints:

1. **Private `.lab` TLD vs. Public ACME Constraints:** Early documentation referenced `*.kester.lab` for cluster endpoints, which Let's Encrypt cannot sign because `.lab` is not a public ICANN TLD. Furthermore, the `nkester.com` registrar (**Squarespace Domains**, inherited from Google Domains) provides no public DNS management API for programmatic ACME `DNS-01` TXT challenges.
2. **Certificate Transparency (CT) Enumeration & Multi-Namespace TLS:** Issuing individual per-service Let's Encrypt certificates publishes internal homelab hostnames (`argocd`, `longhorn`, `workflows`) to public CT logs and requires separate TLS Secrets in each Kubernetes namespace.
3. **Upstream `kubernetes/ingress-nginx` Retirement (March 2026):** Kubernetes SIG Network archived `kubernetes/ingress-nginx` read-only in March 2026 (`v1.15.1` final release; `argocd/apps/ingress-nginx.yaml` currently runs chart `4.10.1` on Cilium VIP `10.10.10.18`), ending future CVE patches and Kubernetes API updates.

## 2. Decision

1. **GCP Cloud Identity Organization & Subzone Delegation (`lab.nkester.com`):**
   * Establish a Google Cloud Identity Free Organization (`nkester.com`) with an isolated `Platform-Infrastructure` Folder and dedicated project (`nkester-homelab-platform`), separate from future `ORSA-Analytics` study projects.
   * Delegate *only* the `lab.nkester.com` subzone from Squarespace (`NS` records, Squarespace DNSSEC disabled) to **Google Cloud DNS** (`lab-nkester-com`), managed declaratively via OpenTofu (`infrastructure/cloud-gcp/`) backed by isolated GitLab HTTP state (`homelab-cloud-gcp`).
   * Provision a least-privilege GCP Service Account (`cert-manager-dns01` with custom `dns.managedZones.list` + zone-scoped `roles/dns.admin`), syncing its Base64 JSON key from GitLab CI/CD Variables (`GCP_CLOUDDNS_SA_KEY`) into Kubernetes via External Secrets Operator (`decodingStrategy: Base64`).

2. **Wildcard TLS (`*.lab.nkester.com`) & Default Controller Certificate:**
   * Deploy `cert-manager` (`v1.21.3`, official Kubernetes `1.33–1.36` support) via native ArgoCD Helm (`ServerSideApply=true`, `ServerSideDiff=true`).
   * Issue a single `letsencrypt-prod` wildcard certificate (`lab.nkester.com`, `*.lab.nkester.com`) into `ingress-nginx/lab-nkester-com-wildcard-tls` and bind it via `controller.extraArgs.default-ssl-certificate`, allowing any `Ingress` in any namespace to terminate trusted HTTPS without cross-namespace Secret duplication or CT log service enumeration.
   * Defer internal East-West / database PKI (`cert-manager` Private CA + `trust-manager`) to **Feature 5.4**.

3. **Wildcard DNS Resolution (`*.lab.nkester.com` & `*.fn.lab.nkester.com`), Deterministic VIP Pinning & Two-Stage Ingress Lifecycle:**
   * Declare `google_dns_record_set` wildcard `A` records (`*.lab.nkester.com. -> 10.10.10.18` for NGINX HTTPS Ingress and `*.fn.lab.nkester.com. -> 10.10.10.17` for Knative Kourier, retiring the legacy `*.kester.lab` placeholder) inside `infrastructure/cloud-gcp/main.tf` so laptops and mobile devices resolve all enclave UIs and serverless functions automatically without per-device `/etc/hosts` setup.
   * Deterministically pin `10.10.10.17` (`kourier-lb-pool`) and `10.10.10.18` (`ingress-nginx-lb-pool` + `lbipam.cilium.io/ips`) via `serviceSelector` rules in `infrastructure/networking/cilium-lb-ipam.yaml`, reserving `10.10.10.19–10.10.10.25` in `homelab-lb-pool` to eliminate Sync Wave VIP race conditions on clean cluster rebuilds.
   * Retain `ingress-nginx` (`4.10.1`) during Feature 4.2 to preserve scope isolation, and migrate all North-South `Ingress` routes to **Cilium Gateway API (`Gateway` + `HTTPRoute`)** during **Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`)** alongside the Plane 1 Cilium/OpenTofu upgrade.

## 3. Consequences
* **Positive:** Zero inbound WAN ports opened on the ER605; root `nkester.com` web/email DNS remains untouched on Squarespace; zero-config browser/mobile/CLI access from both VLAN 10 Ethernet and VLAN 1 Wi-Fi succeeds with publicly trusted TLS; `infrastructure/cloud-gcp/` provides a ready landing zone for Feature 5.3 Velero GCS off-site DR.
* **Negative / Trade-Offs:** Publishing `10.10.10.18` in the `lab.nkester.com` subzone reveals internal RFC 1918 numbering (non-routable over WAN) and relies on WAN reachability once local DNS caches expire (mitigated by optional `/etc/hosts` fallback during extended ISP outages), while `ingress-nginx` remains an interim EOL component until decommissioned in Feature 4.4.
