# Architecture Blueprint: Cilium Gateway API, WireGuard TLS, Cloud DNS Edge & Forecastle Portal

## 1. Abstract
* **Purpose:** Provides automated, publicly trusted ACME DNS-01 wildcard TLS (`lab.nkester.com`, `*.lab.nkester.com`) via `cert-manager` and Google Cloud DNS subzone delegation, centralized North-South HTTPS routing via **Cilium Gateway API** (`10.10.10.18`), transparent East-West pod encryption via **Cilium WireGuard**, and a zero-credential LAN service launchpad (`stakater/Forecastle`) at `https://lab.nkester.com`.
* **Platform Tier:** Layer III (Management & Security Plane) / Cloud Edge
* **Owner:** Platform Engineering & Network Security
* **ADRs:** [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md), [ADR-0014](../adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md)

---

## 2. Logical Design

```mermaid
flowchart TD
    subgraph Cloud["Cloud Edge (GCP Project: nkester-homelab-platform)"]
        SQ["Squarespace Registrar (nkester.com)<br/>NS Delegation: lab -> GCP"]
        CDNS["Google Cloud DNS Zone<br/>lab.nkester.com (apex + *.lab -> 10.10.10.18)"]
        LE["Let's Encrypt ACME v2<br/>(letsencrypt-prod)"]
        GL["GitLab Project 32259774<br/>GCP_CLOUDDNS_SA_KEY + homelab-cloud-gcp State"]
    end

    subgraph K8s["Bare-Metal Talos Enclave (VLAN 10: 10.10.10.0/24 — Cilium WireGuard E-W)"]
        ESO["External Secrets Operator v2.15.0 (v1)<br/>(decodingStrategy: Base64)"]
        CM["cert-manager v1.21.3<br/>(ClusterIssuer + Wildcard Certificate)"]
        GW["Cilium Gateway API (gateway-system)<br/>VIP: 10.10.10.18:443 (from: Same)<br/>HTTPRoutes + per-service ReferenceGrants"]
        FC["Forecastle v2.0.3 (forecastle)<br/>https://lab.nkester.com (gateway-system only)"]
        UIs["Platform Services (WireGuard E-W)<br/>argocd-server:80 | longhorn-frontend:80<br/>argo-workflows-server:2746 | seaweedfs-s3:8333"]
    end

    Client["Workstation / Mobile (VLAN 1 Wi-Fi / VLAN 10)<br/>DNS Resolves lab.nkester.com &amp; *.lab.nkester.com -> 10.10.10.18"]

    SQ --> CDNS
    GL -->|"ClusterSecretStore"| ESO -->|"Secret: clouddns-dns01-solver-sa"| CM
    CM -->|"1. Create _acme-challenge TXT"| CDNS
    LE -->|"2. Verify TXT &amp; Issue Wildcard"| CM
    CM -->|"3. Write Secret: lab-nkester-com-wildcard-tls"| GW
    CDNS -.->|"Apex + Wildcard A: 10.10.10.18"| Client
    Client -->|"HTTPS (HTTP/2 TLS 1.3)"| GW
    GW -->|"ReferenceGrant"| FC
    GW -->|"ReferenceGrant"| UIs
```

* **Service Types:** Cilium Gateway API (`Cilium 1.20.5` standalone Envoy, `GatewayClass/cilium`), Gateway API CRDs (`v1.6.1` vendored), `cert-manager` (`v1.21.3`), and `stakater/forecastle` (`2.1.4` / `v2.0.3`). Legacy `kubernetes/ingress-nginx` is completely decommissioned.
* **Namespaces:** `gateway-system` (centralized `Gateway/homelab-gateway`, `Certificate/lab-nkester-com-wildcard`, and all `HTTPRoute`s), `cert-manager`, `forecastle`, and backend namespaces (`argocd`, `longhorn-system`, `argo-workflows`, `seaweedfs`, `monitoring`) each holding an exact service-scoped `ReferenceGrant`.
* **Communication Pattern:** Outbound-only HTTPS/DNS control plane for ACME DNS-01 issuance; private RFC 1918 North-South HTTPS (`10.10.10.18:443` with `:80` → `301` redirect) and kernel-level **Cilium WireGuard** (`cilium_wg0`) East-West encryption between all cluster nodes.

---

## 3. Implementation Details

* **Repository Paths:**
  * `infrastructure/cloud-gcp/` — OpenTofu module (`homelab-cloud-gcp` GitLab HTTP state) managing GCP APIs, `lab-nkester-com` Cloud DNS Managed Zone, apex `lab.nkester.com. -> 10.10.10.18`, wildcard `*.lab.nkester.com. -> 10.10.10.18`, and `*.fn.lab.nkester.com. -> 10.10.10.17` `A` records, custom `certManagerDnsZoneLister` role, and zone-scoped `roles/dns.admin` binding.
  * `infrastructure/networking/gateway-crds/` & `argocd/apps/gateway-api-crds.yaml` (Sync Wave `-1`) — Vendored `kubernetes-sigs/gateway-api` `v1.6.1` `standard-install.yaml`.
  * `infrastructure/bootstrap/main.tf` (Plane 1 OpenTofu) — Enables `gatewayAPI.enabled: true`, `encryption: { enabled: true, type: wireguard }`, and bounded Cilium Envoy resources (`50m / 128Mi` requests, `512Mi` limit).
  * `argocd/apps/cert-manager.yaml` (Sync Wave `1`) & `infrastructure/networking/cert-manager/` (`cert-manager-config.yaml`, Sync Wave `2`) — Issues `Certificate/lab-nkester-com-wildcard` directly into `gateway-system`.
  * `infrastructure/networking/gateway/` & `argocd/apps/gateway-routes.yaml` (Sync Wave `3`) — Declares `Gateway/homelab-gateway` (`allowedRoutes.namespaces.from: Same`), HTTP→HTTPS `301` redirect, centralized `HTTPRoute`s (`lab.nkester.com`, `argocd.lab.nkester.com`, `longhorn.lab.nkester.com`, `workflows.lab.nkester.com`, `s3.lab.nkester.com` with explicit S3 request timeouts, `grafana.lab.nkester.com`), and per-service `ReferenceGrant`s.
  * `argocd/apps/forecastle.yaml` (Sync Wave `3`) — Hardened non-root `stakater/forecastle` launchpad restricted to `namespaceSelector.matchNames: ["gateway-system"]`, inline data-URI icons, and `Referrer-Policy: no-referrer`.

---

## 4. Resilience & Failure Domains

* **WAN Outage Tolerance:** Let's Encrypt certificates have a 90-day validity window and renew automatically at day 60 (`30d` remaining). During an extended ISP/WAN outage once the 300s DNS TTL expires, workstations can fall back to local `/etc/hosts` (`10.10.10.18`) for offline LAN access.
* **Decoupled Cloud IaC State:** `homelab-cloud-gcp` Terraform state is isolated from `homelab-bootstrap` so cloud DNS and future Feature 5.3 Velero GCS buckets remain manageable even during total bare-metal cluster outages.
* **Zero-Downtime VIP Pinning:** `infrastructure/networking/cilium-lb-ipam.yaml` pins `10.10.10.18` strictly to `gateway-system/cilium-gateway-homelab-gateway` (`gateway-lb-pool`) and `10.10.10.17` to Knative Kourier (`kourier-lb-pool`), reserving `10.10.10.19–10.10.10.25` for staging or future services.

---

## 5. Security Posture

* **Zero Inbound WAN Exposure:** ACME `DNS-01` proves domain control via short-lived `_acme-challenge` TXT records in GCP Cloud DNS; zero port-forwarding (`80`/`443`) exists on the Verizon ONT or ER605 WAN interface.
* **Hostname-Hijack Prevention (`from: Same` + `ReferenceGrant`):** Workload namespaces cannot attach routes to `Gateway/homelab-gateway`. Cross-namespace backend routing is permitted exclusively to exact named Services listed in each backend namespace's `ReferenceGrant`.
* **East-West Encryption:** Cilium WireGuard (`cilium_wg0`, `nodeEncryption: false`) transparently encrypts all cross-node **pod-to-pod** traffic across VLAN 10 (Longhorn replication, Argo Workflows → SeaweedFS S3, Knative Activator → user pods). Host-networked `cilium-envoy` → backend hops traverse VLAN 10 plaintext pending internal service TLS/mTLS in **Feature 5.4**.
* **Interim LAN Risk & Feature 5.5 Roadmap:** `longhorn.lab.nkester.com` and `lab.nkester.com` rely on RFC 1918 LAN isolation until **Feature 5.5 (`Gateway Authentication & Identity Proxy`)** adds native Cilium Gateway API `ExternalAuth` (`GEP-1494`).
* **Zero-Token-in-Git:** The GCP Service Account key flows from encrypted OpenTofu state → Masked GitLab CI/CD Variable (`GCP_CLOUDDNS_SA_KEY`) → ESO `v1` `ExternalSecret` (`decodingStrategy: Base64`).

---

## 6. Verification & Validation (DoD)

Verify `cert-manager` and wildcard `Certificate` health:
```bash
kubectl get clusterissuer,certificate -A
```

Verify `Gateway/homelab-gateway` (`10.10.10.18`, `PROGRAMMED=True`), `HTTPRoute`s, and `ReferenceGrant`s:
```bash
kubectl get gateway,httproute -n gateway-system
```

```bash
kubectl get referencegrant -A
```

Verify Cilium WireGuard mesh status across nodes:
```bash
kubectl -n kube-system exec ds/cilium -- cilium-dbg encrypt status
```

Verify all 6 North-South HTTPS endpoints (`200`, `200`, `200`, `200`, `403`, `200` on `/login`):
```bash
for url in https://lab.nkester.com https://argocd.lab.nkester.com https://longhorn.lab.nkester.com https://workflows.lab.nkester.com https://s3.lab.nkester.com https://grafana.lab.nkester.com/login; do printf "%-42s -> HTTP %s\n" "$url" "$(curl -s -o /dev/null -w '%{http_code}' "$url")"; done
```
