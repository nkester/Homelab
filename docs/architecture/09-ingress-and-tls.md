# Architecture Blueprint: Automated TLS (`cert-manager`), Cloud DNS Edge & North-South Ingress

## 1. Abstract
* **Purpose:** Provides automated, publicly trusted ACME DNS-01 wildcard TLS certificate management (`*.lab.nkester.com`) via `cert-manager` and Google Cloud DNS subzone delegation, paired with North-South HTTPS routing across VLAN 1 and VLAN 10 via Cilium eBPF L2 VIP `10.10.10.18`.
* **Platform Tier:** Layer III (Management & Security Plane) / Cloud Edge
* **Owner:** Platform Engineering & Network Security

---

## 2. Logical Design

```mermaid
flowchart TD
    subgraph Cloud["Cloud Edge (GCP Project: nkester-homelab-platform)"]
        SQ["Squarespace Registrar (nkester.com)<br/>NS Delegation: lab -> GCP"]
        CDNS["Google Cloud DNS Zone<br/>lab.nkester.com (*.lab -> 10.10.10.18)"]
        LE["Let's Encrypt ACME v2<br/>(letsencrypt-prod)"]
        GL["GitLab Project 32259774<br/>GCP_CLOUDDNS_SA_KEY + homelab-cloud-gcp State"]
    end

    subgraph K8s["Bare-Metal Talos Enclave (VLAN 10: 10.10.10.0/24)"]
        ESO["External Secrets Operator<br/>(decodingStrategy: Base64)"]
        CM["cert-manager v1.21.3<br/>(ClusterIssuer + Certificate)"]
        NGINX["NGINX Ingress Controller<br/>Cilium L2 VIP: 10.10.10.18:443<br/>default-ssl-certificate: *.lab.nkester.com"]
        UIs["Platform Services<br/>argocd-server:80 | longhorn-frontend:80 | argo-server:2746 | seaweedfs-s3:8333"]
    end

    Client["Workstation / Mobile (VLAN 1 Wi-Fi / VLAN 10)<br/>DNS Resolves *.lab.nkester.com -> 10.10.10.18"]

    SQ --> CDNS
    GL -->|"ClusterSecretStore"| ESO -->|"Secret: clouddns-dns01-solver-sa"| CM
    CM -->|"1. Create _acme-challenge TXT"| CDNS
    LE -->|"2. Verify TXT & Issue Wildcard"| CM
    CM -->|"3. Write Secret: lab-nkester-com-wildcard-tls"| NGINX
    CDNS -.->|"Wildcard A: 10.10.10.18"| Client
    Client -->|"HTTPS (HTTP/2 TLS 1.3)"| NGINX --> UIs
```

* **Service Types:** Operator (`cert-manager` `v1.21.3`), LoadBalancer Ingress Controller (`ingress-nginx` `4.10.1` — interim pending Feature 4.4 Cilium Gateway API migration per [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md)).
* **Namespaces:** `cert-manager`, `ingress-nginx` (plus `Ingress` objects in `argocd`, `longhorn-system`, `argo-workflows`, and `seaweedfs`).
* **Communication Pattern:** Outbound-only HTTPS/DNS control plane for ACME DNS-01 issuance; strictly private RFC 1918 North-South HTTPS data plane (`10.10.10.18:443`) accessible from VLAN 10 Ethernet and VLAN 1 Wi-Fi across the ER605 gateway.

---

## 3. Implementation Details

* **Repository Paths:**
  * `infrastructure/cloud-gcp/` — OpenTofu module (`homelab-cloud-gcp` GitLab HTTP state) managing GCP APIs, `lab-nkester-com` Cloud DNS Managed Zone, wildcard `*.lab.nkester.com. -> 10.10.10.18` `A` record, custom `certManagerDnsZoneLister` role, and zone-scoped `roles/dns.admin` binding.
  * `argocd/apps/cert-manager.yaml` (Sync Wave `1`) — Native Helm release (`charts.jetstack.io/cert-manager` `v1.21.3`, `crds.enabled: true`, `dns01RecursiveNameservers: "1.1.1.1:53,8.8.8.8:53"`, `ServerSideApply=true`, `ServerSideDiff=true`).
  * `infrastructure/networking/cert-manager/` & `argocd/apps/cert-manager-config.yaml` (Sync Wave `2`) — ESO `ExternalSecret`, `letsencrypt-staging` / `letsencrypt-prod` `ClusterIssuer`s, and `Certificate/lab-nkester-com-wildcard`.
  * `infrastructure/networking/ingress/` & `argocd/apps/ingress-routes.yaml` (Sync Wave `3`) — Production `Ingress` manifests (`argocd.lab.nkester.com`, `longhorn.lab.nkester.com`, `workflows.lab.nkester.com`, `s3.lab.nkester.com`).
* **Cross-Namespace Wildcard Sharing:** `argocd/apps/ingress-nginx.yaml` sets `controller.extraArgs.default-ssl-certificate: "ingress-nginx/lab-nkester-com-wildcard-tls"`, allowing `Ingress` resources in any namespace to omit `tls.secretName` and inherit the wildcard certificate automatically.

---

## 4. Resilience & Failure Domains

* **WAN Outage Tolerance:** Let's Encrypt certificates have a 90-day validity window and renew automatically at day 60 (`30d` remaining). During an extended ISP/WAN outage once the 300s DNS TTL expires, workstations can fall back to local `/etc/hosts` (`10.10.10.18`) for offline LAN access.
* **Decoupled Cloud IaC State:** `homelab-cloud-gcp` Terraform state is isolated from `homelab-bootstrap` so cloud DNS and future Feature 5.3 Velero GCS buckets remain manageable even during total bare-metal cluster outages.
* **Supply-Chain Lifecycle:** Per [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md), retired `kubernetes/ingress-nginx` will be replaced by **Cilium Gateway API** in Feature 4.4 while retaining the exact same `cert-manager` wildcard TLS secret.

---

## 5. Security Posture

* **Zero Inbound WAN Exposure:** ACME `DNS-01` proves domain control via short-lived `_acme-challenge` TXT records in GCP Cloud DNS; zero port-forwarding (`80`/`443`) exists on the Verizon ONT or ER605 WAN interface.
* **Subzone & IAM Blast-Radius Isolation:** Root `nkester.com` records remain isolated on Squarespace. GCP Org Policy `iam.managed.disableServiceAccountKeyCreation` remains enforced org-wide with a surgical override on `nkester-homelab-platform`, and `cert-manager-dns01` holds write permissions (`roles/dns.admin`) *exclusively* on the `lab-nkester-com` zone.
* **Zero-Token-in-Git:** The GCP Service Account key never touches Git or local `.json` files; it flows from encrypted OpenTofu state → Masked GitLab CI/CD Variable (`GCP_CLOUDDNS_SA_KEY`) → ESO `ExternalSecret` (`decodingStrategy: Base64`).

---

## 6. Verification & Validation (DoD)

Verify `cert-manager` and wildcard `Certificate` health:
```bash
kubectl get clusterissuer,certificate -A
```

Verify active `Ingress` bindings on Cilium VIP `10.10.10.18`:
```bash
kubectl get ingress -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,HOSTS:.spec.rules[*].host,ADDRESS:.status.loadBalancer.ingress[*].ip
```

Verify public Let's Encrypt TLS chain and HTTP/2 `200` response (no `-k`):
```bash
curl -sI https://argocd.lab.nkester.com | head -n 5
```
