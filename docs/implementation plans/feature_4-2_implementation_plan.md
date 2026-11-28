# Feature 4.2: Ingress & cert-manager — Implementation Plan

Establish automated, publicly trusted SSL/TLS certificate lifecycle management (**cert-manager**) and declarative external HTTPS routing (**Ingress**) across the bare-metal cluster, eliminating manual `kubectl port-forward` dependencies and enabling secure wireless development access from VLAN 1 into the VLAN 10 Analytic Enclave.

---

## 1. State Retrieval & Audit-Before-Write (ABW)

### Roadmap Alignment (`docs/HomeLab_Project_Roadmap.csv`)
* **Parent Epic:** Epic 4 (`Core Infrastructure Services`) — `In-progress`
* **Preceding Feature:** Feature 4.1 (`Longhorn Distributed Storage`) — `Done` (tagged `v2.4.1`)
* **Active Feature:** Feature 4.2 (`Ingress & cert-manager`) — `In-progress`
* **Git State:** Branch `15-feature-4-2-ingress-cert-manager` (clean working tree, synced with `origin/15-feature-4-2-ingress-cert-manager`)
* **Definition of Done (DoD) Criteria:**
  1. `cert-manager` issuing Let's Encrypt certificates.
  2. Ingress controller routing external traffic.

### Existing Files Audited
* [docs/HomeLab_Project_Roadmap.csv](../HomeLab_Project_Roadmap.csv)
* [docs/Retrospective.csv](../Retrospective.csv) (Features 1.1–4.1, specifically 1.3, 3.1, 3.2, 3.3, 3.4-R, 3.5, and 4.1)
* [docs/hardware_inventory.csv](../hardware_inventory.csv)
* [docs/architecture/01-physical-network.md](../architecture/01-physical-network.md)
* [docs/adr/0009-serverless-knative-ingress.md](../adr/0009-serverless-knative-ingress.md) & [docs/adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md)
* [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md)
* [argocd/apps/ingress-nginx.yaml](../../argocd/apps/ingress-nginx.yaml), [argocd/apps/cilium-lb-ipam.yaml](../../argocd/apps/cilium-lb-ipam.yaml), [argocd/apps/external-secrets-config.yaml](../../argocd/apps/external-secrets-config.yaml), & [argocd/apps/README.md](../../argocd/apps/README.md)
* [infrastructure/networking/cilium-lb-ipam.yaml](../../infrastructure/networking/cilium-lb-ipam.yaml) & [infrastructure/networking/README.md](../../infrastructure/networking/README.md)
* [infrastructure/bootstrap/external-secrets/secret-store.yaml](../../infrastructure/bootstrap/external-secrets/secret-store.yaml)
* [infrastructure/bootstrap/main.tf](../../infrastructure/bootstrap/main.tf) & [infrastructure/bootstrap/terraform.tfvars](../../infrastructure/bootstrap/terraform.tfvars)

### Cross-Layer Datapath & Control-Flow Summary

1. **Control Plane (Automated TLS Certificate Lifecycle — ACME DNS-01):**
   `GitLab CI/CD Variable (DNS Provider API Token)` → `ESO ClusterSecretStore/gitlab-secret-store` → `ExternalSecret` → `Secret` (`cert-manager` namespace) → `cert-manager` (`v1.21.3`, `ClusterIssuer`) → `Public DNS Provider API` (`_acme-challenge.<fqdn>` TXT record) → `Let's Encrypt ACME v2` → Signed TLS `Secret` (`tls.crt` / `tls.key`) written into the target Ingress namespace.
2. **Data Plane (North-South External HTTPS Traffic):**
   `Client Workstation (VLAN 1 WLAN or VLAN 10 Ethernet)` → `DNS Resolution (<app>.<domain> → 10.10.10.18)` → `ER605 Inter-VLAN Routing (VLAN 1 → VLAN 10)` → `Cilium eBPF L2 ARP Announcement (10.10.10.18)` → `ingress-nginx-controller` (`80/TCP` HTTP→HTTPS redirect, `443/TCP` TLS termination using `cert-manager` Secret) → `ClusterIP Service` (`argocd-server`, `longhorn-frontend`, `argo-server`, or validation backend) → `Target Pod`.

### Retrospective Lessons Applied
* **ArgoCD v6.7.18 vs. K8s v1.36.1 Diff-Skew Guardrail (4.1 Improve):** All new ArgoCD `Application` manifests using `ServerSideApply=true` MUST include `argocd.argoproj.io/compare-options: ServerSideDiff=true` until ArgoCD is upgraded in Feature 4.4.
* **Upstream Supply-Chain & Schema Audit (2.4, 3.2, 3.3, 3.4-R, 3.5, 4.1):** Live upstream verification executed prior to planning (findings detailed in Section 2).
* **Native Helm Default (3.2 Improve):** Deploy `cert-manager` directly via ArgoCD native Helm rendering rather than Kustomize-wrapped Helm.
* **Zero-Token-in-Git (3.1, 3.3 Sustain):** DNS provider API credentials for ACME DNS-01 MUST be stored in GitLab CI/CD Variables and synced via `ExternalSecret` (`gitlab-secret-store`), never committed to Git.
* **Pure GitOps Ephemeral Validation (4.1 Sustain):** Execute end-to-end TLS & Ingress verification using a temporary declarative ArgoCD `Application` (`sync-wave: "3"`, `prune: true`) and tear it down via Git deletion.
* **Terminal Scrollback Hygiene (3.5, 4.1 Improve):** Every validation command is isolated in its own markdown code block using field-scoped queries (`-o jsonpath`, `-o custom-columns`, or `-o go-template`).

---

## 2. Hardware, Firmware & Upstream Supply-Chain Pre-Flight Audit

### Upstream Supply-Chain & Version-Skew Findings
1. **`cert-manager` (`v1.21.3` — Verified Compatible & Active FOSS):**
   * **License & Registry:** Apache-2.0 (CNCF Graduated). Official Helm chart available at `https://charts.jetstack.io` (and OCI `oci://quay.io/jetstack/charts/cert-manager`); container images on public `quay.io/jetstack/cert-manager-*`.
   * **Kubernetes `v1.36.1` Compatibility:** `cert-manager v1.21.x` is the **first release with official Kubernetes `1.36` support** (`1.33–1.36`). Earlier minors (`v1.20.x`) only support up to Kubernetes `1.35`.
   * **Helm Values Schema:** Uses `crds.enabled: true` (`crds.keep: true` default) instead of legacy `installCRDs: true`. Requires `ServerSideApply=true` (and `ServerSideDiff=true`) to avoid CRD annotation size limits (`262144` bytes).
2. **`kubernetes/ingress-nginx` — CRITICAL UPSTREAM RETIREMENT FINDING:**
   * `argocd/apps/ingress-nginx.yaml` is currently pinned to chart `4.10.1` (`kubernetes/ingress-nginx`, VIP `10.10.10.18`).
   * **Status:** Kubernetes SIG Network **officially retired `kubernetes/ingress-nginx` in March 2026** (final release `v1.15.1`, GitHub repo archived read-only). Existing charts/images remain downloadable and functional, but **zero future CVE patches or Kubernetes API compatibility updates** will be issued.
   * **Impact:** Handled via Architectural Decision 2 below (retain for Feature 4.2 scope containment + schedule Gateway API migration in Feature 4.4, or migrate immediately).
3. **Domain & Let's Encrypt Compatibility Conflict (`*.kester.lab` vs. DoD #1):**
   * Existing docs ([infrastructure/networking/README.md](../../infrastructure/networking/README.md), [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md)) reference `*.kester.lab`.
   * **Constraint:** Let's Encrypt **cannot** issue certificates for private/non-ICANN TLDs (`.lab`). Satisfying DoD #1 (`cert-manager issuing Let's Encrypt certificates`) strictly requires a **publicly registered domain** (e.g., `*.lab.<yourdomain>.com`) paired with **ACME DNS-01** validation (no inbound WAN ports opened on the ER605).

### Hardware & Firmware Guardrails (Pre-Flight Verified)
1. **ER605 Hardware/Firmware & Inter-VLAN Policy:** Confirmed **ER605 v2 (`2.0.1 Build 20220223 Rel.68551`)** with an **empty Access Control List** (no ER605 ACL rules blocking VLAN 1 ↔ VLAN 10). Note: Cilium eBPF L2 LoadBalancer VIPs (`10.10.10.18`) respond to ARP and TCP/UDP (`80`/`443`), **not** ICMP `ping`; Phase 1 will verify live VIP assignment and TCP `80`/`443` reachability from both VLAN 10 and VLAN 1 Wi-Fi.
2. **Public Domain & DNS Provider:** Confirmed domain **`nkester.com`** (migrated from Google Domains to **Squarespace Domains**), isolating internal enclave services under **`*.lab.nkester.com`** via a single Let's Encrypt ACME DNS-01 **wildcard certificate**. Because Squarespace Domains provides no public DNS API, authoritative DNS strictly for the **`lab.nkester.com` subzone** is delegated via Custom `NS` records (with Squarespace DNSSEC disabled) to **Google Cloud DNS** (`dns01.cloudDNS` built-in first-party `cert-manager` solver), leaving root `nkester.com` records untouched on Squarespace.

---

## 3. Architectural Decisions (Locked)

### Decision 1: Domain & TLS Issuance Strategy (Maps to DoD #1) — **Option A + GCP Cloud DNS Subzone Locked**
* **Selected: Option A (Ideal) — `*.lab.nkester.com` Wildcard Certificate via Let's Encrypt ACME DNS-01 (`dns01.cloudDNS`)**
  * Isolates internal enclave endpoints under `*.lab.nkester.com` via `NS` subzone delegation to **Google Cloud DNS** (consolidating IAM/billing with existing GCP workloads while isolating root `nkester.com` on Squarespace).
  * Stores the least-privilege GCP Service Account JSON key (`base64 -w0`-encoded) in GitLab CI/CD Variables (`GCP_CLOUDDNS_SA_KEY`) and decodes it in-cluster via ESO `decodingStrategy: Base64` into `cert-manager/clouddns-dns01-solver-sa`.
  * Issues a single wildcard `Certificate` (`*.lab.nkester.com`) into the `ingress-nginx` namespace (`secretName: lab-nkester-com-wildcard-tls`) and binds it via `ingress-nginx` Helm value `controller.extraArgs.default-ssl-certificate: "ingress-nginx/lab-nkester-com-wildcard-tls"`.
  * Eliminates Certificate Transparency (CT) log service enumeration, avoids cross-namespace Secret replication operators, requires zero inbound WAN ports, and satisfies DoD #1.
  * *Roadmap Addition:* Internal PKI & Trust Distribution (`cert-manager` Private CA & `trust-manager`) added to the Roadmap as **Feature 5.4** (under Epic 5 `Observability & Security Posture`).

### Decision 2: `ingress-nginx` Upstream Retirement Strategy (Maps to DoD #2) — **Option A Locked**
* **Selected: Option A — Retain `ingress-nginx` (`4.10.1`) in Feature 4.2, Migrate to Cilium Gateway API in Feature 4.4**
  * Completes Feature 4.2 on the existing `ingress-nginx` controller (`10.10.10.18`), documents the March 2026 upstream retirement in **ADR-0012**, and schedules migration to **Cilium Gateway API** in **Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`)** alongside the Plane 1 Cilium/OpenTofu upgrade.

### Decision 3: Internal DNS Resolution to `10.10.10.18` — **Option B Locked**
* **Selected: Option B — Local `/etc/hosts` Mapping (Zero Lock-In for Future Local DNS Resolver)**
  * Maps `*.lab.nkester.com` hostnames (`tls-test.lab.nkester.com`, `argocd.lab.nkester.com`, `longhorn.lab.nkester.com`, `workflows.lab.nkester.com`) to `10.10.10.18` locally on client workstations.
  * Avoids RFC 1918 public DNS exposure and ER605 DNS Rebinding Protection risks while keeping the path completely open to deploy a self-hosted local DNS resolver (AdGuard/Pi-hole/CoreDNS + `external-dns`) later without modifying any Kubernetes or `cert-manager` manifests.

---

## 4. Phased Action Plan (Mapped to DoD)

### Phase 1: Baseline Audit of Live Ingress, VIP & SecretStore State
* **Maps to DoD #1 & #2 (Prerequisite):** Establish empirical ground truth of the live `ingress-nginx` deployment, Cilium LoadBalancer VIP (`10.10.10.18`), and ESO `ClusterSecretStore` before authoring manifests.
* **Proposed Changes:** None (read-only audit phase).
* **Validation Block (Phase 1):**

Check `ingress-nginx` and `external-secrets-config` ArgoCD application status:
```bash
kubectl get applications -n argocd ingress-nginx external-secrets-config cilium-lb-ipam
```

Verify `ingress-nginx` controller pods and assigned Cilium LoadBalancer VIP (`10.10.10.18`):
```bash
kubectl get pods,svc -n ingress-nginx -o wide
```

Verify `IngressClass` registration:
```bash
kubectl get ingressclass -o custom-columns=NAME:.metadata.name,CONTROLLER:.spec.controller,DEFAULT:.metadata.annotations.ingressclass\.kubernetes\.io/is-default-class
```

Verify ESO `ClusterSecretStore/gitlab-secret-store` is `Valid` / `Ready`:
```bash
kubectl get clustersecretstore gitlab-secret-store -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[0].reason,READY:.status.conditions[0].status
```

---

### Phase 2: Deploy `cert-manager` (`v1.21.3`) via Native ArgoCD Helm
* **Maps to DoD #1 (Foundation):** *Install the `cert-manager` controller, webhook, cainjector, and CRDs declaratively via GitOps.*
* **Proposed Changes:**
  * **`argocd/apps/cert-manager.yaml`** (`sync-wave: "1"`, native ArgoCD Helm chart `cert-manager` `v1.21.3` from `https://charts.jetstack.io`, `crds.enabled: true`, `ServerSideApply=true`, `argocd.argoproj.io/compare-options: ServerSideDiff=true`).
    * **What it does:** Declaratively deploys `cert-manager` (`controller`, `webhook`, `cainjector`) and its `cert-manager.io/v1` CRDs (`Certificate`, `ClusterIssuer`, `Issuer`, `CertificateRequest`) into the `cert-manager` namespace.
    * **Why it is needed:** Provides the Kubernetes-native ACME automation engine required to request, solve, store, and auto-renew Let's Encrypt TLS certificates without manual intervention. Using `v1.21.3` guarantees official Kubernetes `v1.36.1` CRD/API compatibility, and `ServerSideDiff=true` prevents the ArgoCD `v6.7.18` client-side schema diff error identified in Feature 4.1.
* **Validation Block (Phase 2):**

Verify ArgoCD `cert-manager` application is `Synced` and `Healthy`:
```bash
kubectl get application -n argocd cert-manager
```

Verify all three `cert-manager` pods (`controller`, `webhook`, `cainjector`) are `Running` and `1/1 Ready`:
```bash
kubectl get pods -n cert-manager -o wide
```

Verify `cert-manager.io` CRDs are registered in the API server:
```bash
kubectl get crd -l app.kubernetes.io/instance=cert-manager -o custom-columns=CRD:.metadata.name
```

---

### Phase 3: Declarative Cloud DNS IaC, ACME `ClusterIssuer`, Wildcard `Certificate` & Zero-Token-in-Git Secret Sync
* **Maps to DoD #1:** *`cert-manager` issuing Let's Encrypt certificates.*
* **Proposed Changes:**
  * **`infrastructure/cloud-gcp/` (`init-state.sh`, `main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `README.md`)**
    * **What it does:** Declarative OpenTofu module (backed by isolated GitLab HTTP state `homelab-cloud-gcp`) that enables core GCP APIs on `nkester-homelab-platform`, provisions the `lab-nkester-com` Cloud DNS Managed Zone (`lab.nkester.com.`), creates a least-privilege Service Account (`cert-manager-dns01` with custom `dns.managedZones.list` + zone-scoped `roles/dns.admin`), and exposes its Base64 JSON key via sensitive output `gcp_clouddns_sa_key_base64` for GitLab CI/CD Variable `GCP_CLOUDDNS_SA_KEY`.
    * **Why it is needed:** Eliminates imperative `gcloud` drift, keeps `.env`'s GitLab PAT narrowly scoped to Terraform state only, prevents `.json` private keys from ever touching local workstation disk, and establishes the reusable GCP landing zone for Feature 5.3 Velero DR.
  * **`infrastructure/networking/cert-manager/clouddns-external-secret.yaml`**
    * **What it does:** Declares an `ExternalSecret` (`clouddns-dns01-solver-sa`) in the `cert-manager` namespace referencing `ClusterSecretStore/gitlab-secret-store` to pull `GCP_CLOUDDNS_SA_KEY` from GitLab CI/CD Variables using `decodingStrategy: Base64` into Secret key `service-account.json`.
    * **Why it is needed:** Enforces **Zero-Token-in-Git** and prevents multi-line JSON newline corruption in GitLab CI/CD Variables while giving `cert-manager` least-privilege DNS write access to the `lab.nkester.com` Cloud DNS Managed Zone.
  * **`infrastructure/networking/cert-manager/cluster-issuer-staging.yaml` & `cluster-issuer-prod.yaml`**
    * **What it does:** Declares `ClusterIssuer/letsencrypt-staging` (`https://acme-staging-v02.api.letsencrypt.org/directory`) and `ClusterIssuer/letsencrypt-prod` (`https://acme-v02.api.letsencrypt.org/directory`) using `cert-manager`'s built-in `dns01.cloudDNS` solver (`project`, `hostedZoneName`, and `serviceAccountSecretRef`).
    * **Why it is needed:** Staging validates the full GCP Cloud DNS subzone delegation + ESO `Base64` JSON secret flow without risking Let's Encrypt production rate limits (50 certs/week); Production issues the publicly trusted `*.lab.nkester.com` wildcard certificate.
  * **`infrastructure/networking/cert-manager/wildcard-certificate.yaml`**
    * **What it does:** Declares a `Certificate` (`lab-nkester-com-wildcard`) in the `ingress-nginx` namespace requesting `dnsNames: ["*.lab.nkester.com"]` stored in `secretName: lab-nkester-com-wildcard-tls` (staged first against `letsencrypt-staging`, then promoted to `letsencrypt-prod`).
    * **Why it is needed:** A single wildcard certificate prevents internal service inventory enumeration in public CT logs and serves all namespaces cleanly via `ingress-nginx`'s `--default-ssl-certificate` flag.
  * **`argocd/apps/ingress-nginx.yaml`** *(Helm values addition)*
    * **What it does:** Adds `controller.extraArgs.default-ssl-certificate: "ingress-nginx/lab-nkester-com-wildcard-tls"` to `ingress-nginx` Helm values.
    * **Why it is needed:** Enables any `Ingress` in any namespace (`argocd`, `longhorn-system`, `argo-workflows`, `ingress-validation`) to terminate TLS for `*.lab.nkester.com` without duplicating TLS `Secret` objects across namespaces.
  * **`infrastructure/networking/cert-manager/kustomization.yaml` & `argocd/apps/cert-manager-config.yaml`** (`sync-wave: "2"`, `ServerSideApply=true`, `ServerSideDiff=true`)
    * **What it does:** Registers the `ExternalSecret`, `ClusterIssuer`s, and wildcard `Certificate` under ArgoCD App-of-Apps at Sync Wave `2` (strictly after `cert-manager` CRDs and `external-secrets-config` at Sync Wave `1`).
    * **Why it is needed:** Guarantees deterministic dependency ordering during clean cluster bootstraps and eliminates imperative `kubectl apply` mutations.
* **Validation Block (Phase 3):**

Verify `cert-manager-config` ArgoCD application is `Synced` and `Healthy`:
```bash
kubectl get application -n argocd cert-manager-config
```

Verify the ESO `ExternalSecret` synced the DNS API token into `cert-manager`:
```bash
kubectl get externalsecret -n cert-manager -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[0].reason,READY:.status.conditions[0].status
```

Verify both `ClusterIssuer` resources report `Ready=True` (ACME account registered):
```bash
kubectl get clusterissuer -o custom-columns=NAME:.metadata.name,READY:.status.conditions[0].status,MESSAGE:.status.conditions[0].message
```

Verify the `*.lab.nkester.com` wildcard `Certificate` transitions to `Ready=True`:
```bash
kubectl get certificate,order,challenge -n ingress-nginx
```

---

### Phase 4: Declarative Ephemeral TLS & External Ingress Validation
* **Maps to DoD #1 & #2:** *Empirically prove Let's Encrypt wildcard TLS termination and external HTTPS routing through the Ingress controller, then cleanly prune the test workload.*
* **Proposed Changes:**
  * **`infrastructure/networking/validation/` & `argocd/apps/ingress-validation.yaml`** (Temporary ArgoCD `Application`, `sync-wave: "3"`, `prune: true`, `ServerSideDiff=true`)
    * **What it does:** Deploys a minimal HTTP echo `Deployment` + `ClusterIP Service` + TLS-enabled `Ingress` (`ingressClassName: nginx`, host `tls-test.lab.nkester.com`, using the `ingress-nginx` wildcard default TLS cert) into an isolated `ingress-validation` namespace.
    * **Why it is needed:** Provides deterministic, repeatable proof of both DoD criteria (Let's Encrypt wildcard TLS + NGINX routing + Cilium L2 VIP `10.10.10.18` reachability) under pure GitOps—eliminating imperative test pods and verifying automated cleanup upon Git deletion.
* **Validation Block (Phase 4):**

Verify the `Ingress` binds to `10.10.10.18`:
```bash
kubectl get ingress -n ingress-validation -o custom-columns=NAME:.metadata.name,CLASS:.spec.ingressClassName,HOSTS:.spec.rules[*].host,ADDRESS:.status.loadBalancer.ingress[*].ip
```

Verify live external HTTPS response and Let's Encrypt wildcard TLS chain (`*.lab.nkester.com`) from workstation:
```bash
curl -svI --resolve "tls-test.lab.nkester.com:443:10.10.10.18" "https://tls-test.lab.nkester.com/" 2>&1 | grep -E "HTTP/|subject:|issuer:|expire date:"
```

Verify clean teardown after removing `argocd/apps/ingress-validation.yaml` via Git:
```bash
kubectl get ns ingress-validation
```

---

### Phase 5: Production Platform Ingress Routes, ADR & Documentation Re-Baseline
* **Maps to DoD #2 & Governance:** *Expose core management UIs over automated HTTPS (`*.lab.nkester.com`) and eliminate configuration/documentation drift.*
* **Proposed Changes:**
  * **`infrastructure/networking/ingress/` & `argocd/apps/ingress-routes.yaml`** (`sync-wave: "3"`, `ServerSideApply=true`, `ServerSideDiff=true`)
    * **What it does:** Declares production TLS `Ingress` resources (served by the `*.lab.nkester.com` wildcard cert) for core platform services: **ArgoCD** (`argocd.lab.nkester.com` → `argocd/argocd-server:80`), **Longhorn UI** (`longhorn.lab.nkester.com` → `longhorn-system/longhorn-frontend:80`), and **Argo Workflows** (`workflows.lab.nkester.com` → `argo-workflows/argo-server:2746` with `nginx.ingress.kubernetes.io/backend-protocol: "HTTPS"`).
    * **Why it is needed:** Replaces manual `kubectl port-forward` sessions with persistent, TLS-encrypted HTTPS endpoints mapped via workstation `/etc/hosts` (`10.10.10.18`).
  * **`docs/adr/0012-ingress-tls-and-nginx-retirement.md`**
    * **What it does:** Records the Feature 4.2 architectural decisions (`*.lab.nkester.com` wildcard Let's Encrypt DNS-01, local `/etc/hosts` resolution with future local DNS path, deferred Epic 6 internal Private CA `ClusterIssuer`, and the upstream March 2026 `kubernetes/ingress-nginx` retirement with planned Cilium Gateway API migration in Feature 4.4).
    * **Why it is needed:** Maintains ADR governance and tracks supply-chain remediation debt formally.
  * **Documentation Re-Baseline:** Update [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md), [infrastructure/networking/README.md](../../infrastructure/networking/README.md), [argocd/apps/README.md](../../argocd/apps/README.md), and author `docs/architecture/09-ingress-and-tls.md`.
    * **What it does:** Aligns all runbooks, Sync Wave tables, IPAM/DNS documentation, and architecture blueprints with the deployed HTTPS Ingress and `cert-manager` topology.
    * **Why it is needed:** Prevents documentation drift before moving to Feature 4.3 (FOSS S3 Migration).
* **Validation Block (Phase 5):**

Verify the wildcard `Certificate` is `Ready=True`:
```bash
kubectl get certificate -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,READY:.status.conditions[0].status,SECRET:.spec.secretName
```

Verify all production `Ingress` resources are bound to `10.10.10.18`:
```bash
kubectl get ingress -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,HOSTS:.spec.rules[*].host,ADDRESS:.status.loadBalancer.ingress[*].ip
```

Verify live HTTPS reachability to ArgoCD UI without `-k` (validating public Let's Encrypt TLS trust):
```bash
curl -sI "https://argocd.lab.nkester.com" | head -n 5
```

---

## 5. Gate Check Status

* **Decision 1:** Locked — **Option A + GCP Cloud DNS Subzone (`lab.nkester.com`)** (`*.lab.nkester.com` wildcard Let's Encrypt ACME DNS-01 via `dns01.cloudDNS` + ESO `GCP_CLOUDDNS_SA_KEY` with `decodingStrategy: Base64`; Internal PKI & Trust Distribution logged as **Feature 5.4**).
* **Decision 2:** Locked — **Option A** (Retain `ingress-nginx` for Feature 4.2; log ADR-0012; migrate to Cilium Gateway API in Feature 4.4).
* **Decision 3:** Locked — **Option B** (Local `/etc/hosts` mapping to `10.10.10.18`; zero lock-in for future local DNS resolver).
* **ER605 Pre-Flight:** Confirmed **ER605 v2 (`2.0.1 Build 20220223 Rel.68551`)**, Access Control list empty; TCP `80`/`443` reachability to `10.10.10.18` verified from both VLAN 10 and VLAN 1 Wi-Fi.
* **Status:** **Phases 1 & 2 Verified** (`cert-manager` `v1.21.3` `Synced`/`Healthy`, CRDs registered, `gitlab-secret-store` `Valid`/`True`). Proceeding to **Phase 3**.
