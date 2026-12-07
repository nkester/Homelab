# Feature 4.4: Platform Lifecycle & Version Debt Remediation — Implementation Plan

Execute a deterministic, zero-quorum-loss lifecycle upgrade across Plane 1 (Talos Linux, OpenTofu `siderolabs/talos` `0.12.0` GA, Cilium CNI + WireGuard East-West encryption, and ArgoCD) and Plane 2/3 operators (External Secrets Operator, Knative Operator/Serving, and Argo Workflows), harden `SeaweedFS` and `gitlab-runner` security contexts/RBAC, migrate North-South HTTPS routing from retired `ingress-nginx` to **Cilium Gateway API** (`Gateway` + `HTTPRoute` + Let's Encrypt wildcard TLS per [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md)), prune lingering Epic 3 test/CI scaffolding with automated workflow garbage collection, and deploy a zero-credential LAN-only service launchpad (**`stakater/Forecastle`**) at `https://lab.nkester.com` prior to Epic 5 observability and Zero-Trust network policy enforcement.

---

## 1. State Retrieval & Audit-Before-Write (ABW)

### Roadmap Alignment (`docs/HomeLab_Project_Roadmap.csv`)
* **Parent Epic:** Epic 4 (`Core Infrastructure Services`) — `In-progress`
* **Preceding Feature:** Feature 4.3 (`FOSS S3 Object Storage Migration (SeaweedFS / Garage)`) — `Done` (tagged `v2.4.3`)
* **Active Feature:** Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`) — `In-progress`
* **Downstream Epic 5 Addition:** Added **Feature 5.5 (`Gateway Authentication & Identity Proxy — Cilium ExternalAuth`)** to [docs/HomeLab_Project_Roadmap.csv](../HomeLab_Project_Roadmap.csv) and [README.md](../../README.md) to enforce ESO-backed Basic-Auth / forward-auth in front of unauthenticated management UIs (`Longhorn`, `Forecastle`) and prepare shared identity gating for Epic 6 IDEs.
* **Git State:** Cut a dedicated `feature-4-4-...` branch from `Epic-4_Core-Infrastructure-Services` (`c80b6d7`, `v2.4.3`) prior to committing runtime changes (Core Invariant #2).
* **Definition of Done (DoD) Criteria:**
  1. All 3 Talos nodes upgraded declaratively via OpenTofu with zero cluster quorum loss.
  2. Knative Operator & Serving upgraded to a Kubernetes-supported release with zero `v1` `Endpoints` deprecation warnings.
  3. Pinned core Helm charts (`Cilium`, `ArgoCD`, `ESO`) audited and updated via GitOps/IaC, including explicit SeaweedFS pod/container `securityContext` hardening and `argo-workflows` migration off `quick-start-minimal.yaml`.
  4. Retired `ingress-nginx` migrated to Cilium Gateway API (`HTTPRoute` + wildcard TLS) and cleanly decommissioned ([ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md)).
  5. End-to-end smoke tests (`Longhorn`, `S3`, `HTTPS Gateway`, `Argo Workflows -> Knative` scale-to-zero) pass post-upgrade.
  6. Legacy Epic 3 demo/test artifacts (`.gitlab-ci.yml` dummy `dag-workflow` auto-trigger, orphaned `test-dag-workflow.yaml`, and permanent `knative-test-service`) refactored or pruned with workflow `ttlStrategy` GC enforced.
  7. LAN-only service discovery portal (FOSS `Homepage` / `Forecastle`) deployed at `https://lab.nkester.com` with automated Kubernetes route discovery.

### Existing Files Audited
* **Governance & Architecture:** [docs/HomeLab_Project_Roadmap.csv](../HomeLab_Project_Roadmap.csv), [docs/Retrospective.csv](../Retrospective.csv), [docs/hardware_inventory.csv](../hardware_inventory.csv), [README.md](../../README.md), [docs/README.md](../README.md), [docs/adr/0004-cni-and-datapath.md](../adr/0004-cni-and-datapath.md), [docs/adr/0006-exclude-cilium-identities-from-argocd-pruning.md](../adr/0006-exclude-cilium-identities-from-argocd-pruning.md), [docs/adr/0010-plane-1-remote-state-and-hardware-consolidation.md](../adr/0010-plane-1-remote-state-and-hardware-consolidation.md), [docs/adr/0012-ingress-tls-and-nginx-retirement.md](../adr/0012-ingress-tls-and-nginx-retirement.md), [docs/adr/0013-seaweedfs-s3-architecture.md](../adr/0013-seaweedfs-s3-architecture.md), [docs/architecture/06-external-secrets-integration.md](../architecture/06-external-secrets-integration.md), [docs/architecture/08-serverless-execution.md](../architecture/08-serverless-execution.md), [docs/architecture/09-ingress-and-tls.md](../architecture/09-ingress-and-tls.md), [docs/logs/epic-3.md](../logs/epic-3.md), [docs/logs/epic-3-refactor-hardware-and-state-consolidation.md](../logs/epic-3-refactor-hardware-and-state-consolidation.md), [docs/logs/epic-4.md](../logs/epic-4.md), [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md)
* **Plane 1 (Bare-Metal & Cloud IaC):** [infrastructure/bootstrap/README.md](../../infrastructure/bootstrap/README.md), [infrastructure/bootstrap/main.tf](../../infrastructure/bootstrap/main.tf), [infrastructure/bootstrap/variables.tf](../../infrastructure/bootstrap/variables.tf), [infrastructure/bootstrap/terraform.tfvars](../../infrastructure/bootstrap/terraform.tfvars), [infrastructure/bootstrap/init-state.sh](../../infrastructure/bootstrap/init-state.sh), [infrastructure/cloud-gcp/main.tf](../../infrastructure/cloud-gcp/main.tf), [infrastructure/cloud-gcp/variables.tf](../../infrastructure/cloud-gcp/variables.tf), [infrastructure/cloud-gcp/outputs.tf](../../infrastructure/cloud-gcp/outputs.tf)
* **Plane 2/3 (GitOps Control Plane & Services):** [argocd/root-app.yaml](../../argocd/root-app.yaml), [argocd/apps/README.md](../../argocd/apps/README.md), [argocd/system-config/argocd-cm-patch.yaml](../../argocd/system-config/argocd-cm-patch.yaml), [argocd/apps/cilium-lb-ipam.yaml](../../argocd/apps/cilium-lb-ipam.yaml), [argocd/apps/external-secrets-operator.yaml](../../argocd/apps/external-secrets-operator.yaml), [argocd/apps/external-secrets-config.yaml](../../argocd/apps/external-secrets-config.yaml), [argocd/apps/longhorn.yaml](../../argocd/apps/longhorn.yaml), [argocd/apps/seaweedfs.yaml](../../argocd/apps/seaweedfs.yaml), [argocd/apps/argo-workflows.yaml](../../argocd/apps/argo-workflows.yaml), [argocd/apps/gitlab-runner.yaml](../../argocd/apps/gitlab-runner.yaml), [argocd/apps/cert-manager.yaml](../../argocd/apps/cert-manager.yaml), [argocd/apps/cert-manager-config.yaml](../../argocd/apps/cert-manager-config.yaml), [argocd/apps/ingress-nginx.yaml](../../argocd/apps/ingress-nginx.yaml), [argocd/apps/ingress-routes.yaml](../../argocd/apps/ingress-routes.yaml), [argocd/apps/knative-operator.yaml](../../argocd/apps/knative-operator.yaml), [argocd/apps/knative-serving.yaml](../../argocd/apps/knative-serving.yaml), [argocd/apps/knative-test-service.yaml](../../argocd/apps/knative-test-service.yaml)
* **Workload, Networking, Secret & CI Manifests:** [.gitlab-ci.yml](../../.gitlab-ci.yml), [infrastructure/networking/cilium-lb-ipam.yaml](../../infrastructure/networking/cilium-lb-ipam.yaml), [infrastructure/networking/README.md](../../infrastructure/networking/README.md), [infrastructure/networking/cert-manager/wildcard-certificate.yaml](../../infrastructure/networking/cert-manager/wildcard-certificate.yaml), [infrastructure/networking/cert-manager/clouddns-external-secret.yaml](../../infrastructure/networking/cert-manager/clouddns-external-secret.yaml), [infrastructure/networking/ingress/kustomization.yaml](../../infrastructure/networking/ingress/kustomization.yaml) *(+ 4 `Ingress` manifests)*, [infrastructure/bootstrap/external-secrets/secret-store.yaml](../../infrastructure/bootstrap/external-secrets/secret-store.yaml), [infrastructure/bootstrap/gitlab-runner/gitlab-runner-deployment.yaml](../../infrastructure/bootstrap/gitlab-runner/gitlab-runner-deployment.yaml), [infrastructure/storage/seaweedfs/s3-external-secret.yaml](../../infrastructure/storage/seaweedfs/s3-external-secret.yaml), [infrastructure/bootstrap/argo-workflows/kustomization.yaml](../../infrastructure/bootstrap/argo-workflows/kustomization.yaml), [infrastructure/bootstrap/argo-workflows/gitlab-runner-rbac.yaml](../../infrastructure/bootstrap/argo-workflows/gitlab-runner-rbac.yaml), [infrastructure/bootstrap/argo-workflows/dag-workflow-template.yaml](../../infrastructure/bootstrap/argo-workflows/dag-workflow-template.yaml), [infrastructure/bootstrap/argo-workflows/test-dag-workflow.yaml](../../infrastructure/bootstrap/argo-workflows/test-dag-workflow.yaml), [infrastructure/bootstrap/argo-workflows/knative-trigger-workflow-template.yaml](../../infrastructure/bootstrap/argo-workflows/knative-trigger-workflow-template.yaml), [infrastructure/bootstrap/argo-workflows/argo-s3-external-secret.yaml](../../infrastructure/bootstrap/argo-workflows/argo-s3-external-secret.yaml), [infrastructure/serverless/knative/operator/kustomization.yaml](../../infrastructure/serverless/knative/operator/kustomization.yaml), [infrastructure/serverless/knative/serving/knative-serving-cr.yaml](../../infrastructure/serverless/knative/serving/knative-serving-cr.yaml), [infrastructure/serverless/knative/test-service/test-ksvc.yaml](../../infrastructure/serverless/knative/test-service/test-ksvc.yaml)

### Critical ABW Discoveries & Multi-Order Risk Traps

1. **Missing Cloud DNS Zone-Apex `A` Record for `https://lab.nkester.com` (DoD #7 Blocker):**
   * [`infrastructure/cloud-gcp/main.tf`](../../infrastructure/cloud-gcp/main.tf) declares `*.lab.nkester.com. -> 10.10.10.18` and `*.fn.lab.nkester.com. -> 10.10.10.17`, **but omits an apex `A` record for `lab.nkester.com.`**. Per RFC 4592, a DNS wildcard never matches the zone apex. While [`wildcard-certificate.yaml`](../../infrastructure/networking/cert-manager/wildcard-certificate.yaml) already covers both `"lab.nkester.com"` and `"*.lab.nkester.com"`, Phase 2 must add `google_dns_record_set.lab_apex` (`lab.nkester.com. -> 10.10.10.18`) in `homelab-cloud-gcp`.
2. **Talos OpenTofu Upgrade Semantics & PKI Root-of-Trust Protection (DoD #1):**
   * [`infrastructure/bootstrap/main.tf`](../../infrastructure/bootstrap/main.tf) runs `siderolabs/talos = "0.12.0-alpha.5"` with `talos_machine_configuration_apply`. Upgrading to `0.12.0` GA and migrating to `talos_machine` + `talos_image_factory_schematic` enables declarative OS image upgrades, **provided** `talos_machine_secrets.this.talos_version` stays pinned to `"v1.13.7"` (protecting cluster PKI) and rolling upgrades run sequentially (`-parallelism=1` / per-node targeting) with Longhorn replica health gates between nodes.
3. **Cilium Gateway API CRD Informer Trap, DR Chicken-and-Egg & WireGuard East-West Encryption (DoD #3 & #4):**
   * Enabling `gatewayAPI.enabled: true` on Cilium (`1.19.x` / `1.20.x`) crash-loops `cilium-operator` if `TLSRoute` CRDs are absent at startup, and on a clean DR `tofu apply`, `helm_release.cilium` executes *before* ArgoCD boots. Vendoring SHA-256-verified Gateway API CRDs into `argocd/apps/gateway-api-crds.yaml` (Sync Wave `-1`) *and* registering the CRD bundle in Talos `cluster.extraManifests` prevents both failure modes.
   * Simultaneously, because Talos Linux compiles `CONFIG_WIREGUARD` natively in-kernel and Cilium already runs `routingMode: native` (no VXLAN double-encapsulation), enabling `encryption: { enabled: true, type: wireguard }` inside `helm_release.cilium` encrypts 100% of cross-node East-West pod traffic across `TL-SG108E` on UDP `51871` (`cilium_wg0`).
4. **External Secrets Operator `v1beta1` → `v1` API Migration (DoD #3):**
   * Upgrading `external-secrets` (`0.10.3` → `2.x`) transitions `ClusterSecretStore` and `ExternalSecret` to `external-secrets.io/v1`. All four ESO manifests (`secret-store.yaml`, `clouddns-external-secret.yaml`, `s3-external-secret.yaml`, and `argo-s3-external-secret.yaml`) must migrate from `v1beta1` to `v1` alongside `ServerSideApply=true`.
5. **Knative `v1.14.0` 10-Minor-Version Skew vs. Zero Stateful Workloads (DoD #2 & #6):**
   * Knative Operator forbids minor-version skipping in place. Because zero stateful Knative workloads exist (only `knative-test-service`, pruned under DoD #6), tearing down `v1.14.0` and fresh-bootstrapping `v1.24.x` via the official `https://knative.github.io/operator` Helm chart eliminates 10 hops of webhook skew.
6. **Longhorn `v1.6.2` Scope Boundary:**
   * Longhorn blocks minor-version skipping and mandates verified off-cluster backups before engine upgrades (arriving in **Feature 5.3 `Velero`**). Longhorn remains on `1.6.2` in Feature 4.4 and is verified post-Talos-upgrade in Phase 7 (DoD #5).

### Cross-Layer Datapath & Control-Flow Summary

```mermaid
flowchart TD
    subgraph Plane1["Plane 1: Bare-Metal OS, CNI & Cloud Edge (OpenTofu HTTP State)"]
        GCP["GCP Cloud DNS (homelab-cloud-gcp)<br/>lab.nkester.com + *.lab -> 10.10.10.18<br/>*.fn.lab -> 10.10.10.17"]
        Talos["Talos Linux v1.14.x (homelab-bootstrap)<br/>controlplane-1 (.51) | worker-1 (.52) | worker-2 (.53)<br/>K8s v1.36.x + Cilium WireGuard (UDP :51871) + ArgoCD v3.x"]
    end

    subgraph Plane2["Plane 2/3: GitOps & Cilium Gateway API (VLAN 10)"]
        GW["Cilium Envoy Gateway (gateway-system)<br/>VIP: 10.10.10.18 (:80 -> 301 :443)<br/>Wildcard TLS: lab.nkester.com + *.lab.nkester.com"]
        Portal["Forecastle Launchpad (https://lab.nkester.com)<br/>Zero-Credential Read-Only HTTPRoute Discovery"]
        Routes["Namespace HTTPRoutes (WireGuard-Encrypted E-W)<br/>argocd | longhorn | workflows | s3"]
        WF["Argo Workflows (Helm + ESO S3 + ttlStrategy GC)"]
        KN["Knative Serving v1.24.x (EndpointSlice + Kourier .17)"]
    end

    Client["VLAN 1 Wi-Fi / VLAN 10 Workstation"] -->|"DNS A: 10.10.10.18"| GCP
    Client -->|"HTTPS TLS 1.3"| GW
    GW -->|"Host: lab.nkester.com"| Portal
    GW -->|"Host: *.lab.nkester.com"| Routes
    Portal -.->|"Read-Only K8s API Watch"| Routes
    WF -->|"WireGuard E-W Scale-from-Zero Trigger"| KN
```

---

## 2. Hardware, Firmware, Tooling & Upstream Supply-Chain Pre-Flight Audit

| Component | Current Version | Target Release Series (Verified 2026) | License & Registry | K8s `v1.36` / Platform Compatibility Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Talos Linux & Provider** | `v1.13.7` / `0.12.0-alpha.5` | **Talos `v1.14.x`** / **`siderolabs/talos` `0.12.0` GA** | `MPL-2.0` (`factory.talos.dev`) | Talos `v1.14` supports K8s `v1.33–v1.37` (retaining live K8s `v1.36.x`) and compiles `CONFIG_WIREGUARD` in-kernel; `0.12.0` provides `talos_machine` & `talos_image_factory_schematic`. |
| **Cilium CNI, Gateway API & WireGuard** | `1.15.5` (OpenTofu Helm) | **Cilium `1.19.x` / `1.20.x`** *(exact latest stable verified in Phase 1)* + **Gateway API `v1.4.1`** | `Apache-2.0` (`quay.io/cilium/*`) | Managed strictly in Plane 1 `main.tf` (ADR-0010); enables `gatewayAPI.enabled: true`, `encryption: { enabled: true, type: wireguard }`, and explicit `envoy.resources` limits. *(Note: Cilium `1.20+` also unlocks native Gateway API `ExternalAuth` for Feature 5.5).* |
| **ArgoCD** | `6.7.18` (App `v2.10.x`) | **`argo-cd` `9.x` / `10.x`** *(App `v3.x`, verified in Phase 1)* | `Apache-2.0` (`quay.io/argoproj/argocd`) | Managed strictly in Plane 1 `main.tf` (`crds.install: true`); resolves K8s `v1.36` `.status.terminatingReplicas` schema diff skew. |
| **External Secrets Operator** | `0.10.3` | **`external-secrets` `2.x`** *(verified in Phase 1)* | `Apache-2.0` (`ghcr.io/external-secrets/external-secrets`) | Promotes `ClusterSecretStore` & `ExternalSecret` to `external-secrets.io/v1`; requires `ServerSideApply=true`. |
| **Argo Workflows** | `v3.5.4` (`quick-start-minimal.yaml`) | **`argo-workflows` Helm `1.x` / `2.x`** *(verified in Phase 1)* | `Apache-2.0` (`quay.io/argoproj/*`) | Official `argoproj/argo-helm` chart with `controller.workflowDefaults` (`ttlStrategy` + `podGC`), `server.authModes: ["client"]`, and `server.secure: false` over WireGuard-encrypted pod network. |
| **Knative Operator & Serving** | `v1.14.0` (Kustomize URL) | **Knative `v1.24.x`** *(official Helm repo, verified in Phase 1)* | `Apache-2.0` (`gcr.io/knative-releases/*` / `ghcr.io/knative/*`) | Official K8s `1.35–1.36` support with native `discovery.k8s.io/v1` `EndpointSlice` reconcilers (zero `v1 Endpoints` deprecation warnings). |
| **SeaweedFS** | `4.56.0` | **`4.56.0`+ with hardened `securityContext`** | `Apache-2.0` (`chrislusf/seaweedfs`) | Enforces `runAsNonRoot: true`, `fsGroupChangePolicy: "OnRootMismatch"`, `automountServiceAccountToken: false`, and `RuntimeDefault` seccomp. |
| **Service Portal (`Forecastle`)** | *Not deployed* | **`stakater/forecastle`** *(latest stable Helm chart, verified in Phase 1)* | `Apache-2.0` (`ghcr.io/stakater/forecastle` / Docker Hub) | Official Stakater Helm chart (`https://stakater.github.io/stakater-charts`); zero-credential static launcher with native `HTTPRoute` (`forecastle.stakater.com/*`) auto-discovery. |

---

## 3. Architectural Decisions (Locked)

### Decision 1: Plane 1 Declarative Talos OS Upgrade Mechanism (DoD #1) — **Option A Locked**
* **Selected: Option A — Upgrade `siderolabs/talos` to `0.12.0` GA + Adopt `talos_machine` & `talos_image_factory_schematic`**
  * Replaces hardcoded schematic hex hashes in `infrastructure/bootstrap/` with declarative `talos_image_factory_schematic` resources (`controlplane` + `worker`), migrates `talos_machine_configuration_apply` → `talos_machine` while keeping `talos_machine_secrets.this.talos_version = "v1.13.7"` immutable (`0` PKI replacements in `tofu plan`), and executes sequential rolling upgrades to Talos `v1.14.x` (`-parallelism=1`: `controlplane-1` → Longhorn Healthy Gate → `worker-1` → Longhorn Healthy Gate → `worker-2`) on supported Kubernetes `v1.36.x`.
* *(Rejected: Option B — Retaining `talos_machine_configuration_apply` + out-of-band `talosctl upgrade`).*

### Decision 2: Plane 1 vs. Plane 2 Ownership of `Cilium` & `ArgoCD` Helm Releases (DoD #3) — **Option B Locked**
* **Selected: Option B — Strict Two-Plane Split (`Cilium` + `ArgoCD` in Plane 1 OpenTofu `main.tf`; `ESO` + `Argo Workflows` + `SeaweedFS` in `/argocd/apps/`)**
  * Preserves the foundational [ADR-0010](../adr/0010-plane-1-remote-state-and-hardware-consolidation.md) two-plane boundary: `helm_release.cilium` (upgraded with `gatewayAPI.enabled: true` and `encryption: { enabled: true, type: wireguard }`) and `helm_release.argocd` (`crds.install: true`) remain managed *exclusively* in committed `infrastructure/bootstrap/main.tf` via `tofu plan`/`tofu apply` (zero `ignore_changes` drift blindness, zero circular CNI self-pruning deadlock, and strict separation preventing Plane 2 `argocd-deploy` commits from mutating host-privileged eBPF containers).
* *(Rejected: Option A — Self-managing `/argocd/apps/cilium.yaml` & `argocd.yaml`, due to kernel-privilege escalation surface, circular CNI outage deadlock, and masked `ignore_changes` IaC drift).*

### Decision 3: Knative `v1.14.0` → `v1.24.x` Upgrade Path (DoD #2 & DoD #6) — **Option A Locked**
* **Selected: Option A — Clean Declarative GitOps Tear-Down & Fresh Re-Bootstrap on Latest `v1.24.x`**
  * Sequentially prunes Epic 3 demo `knative-test-service` → `knative-serving` → `knative-operator` (`v1.14.0` + legacy CRDs), then fresh-bootstraps `knative-operator` via official native ArgoCD Helm (`https://knative.github.io/operator`) and `KnativeServing` (`v1.24.x`, Kourier on `10.10.10.17`, native `EndpointSlice` mode).
* *(Rejected: Option B — Sequential 10-hop minor-version stepping across `1.14` → `1.24`).*

### Decision 4: Cilium Gateway API Cutover & Wildcard TLS Namespace Topology (DoD #4 & ADR-0012) — **Option A + Row 2B (`from: Same` + `ReferenceGrant`) Locked**
* **Selected: Option A — Staged VIP Validation on `10.10.10.19` → Atomic `10.10.10.18` Swap into Dedicated `gateway-system` Namespace (`allowedRoutes.namespaces.from: Same`)**
  * Provisions `Certificate/lab-nkester-com-wildcard` (`lab.nkester.com` + `*.lab.nkester.com`), `Gateway/homelab-gateway` (`allowedRoutes.namespaces.from: Same`), and *all* `HTTPRoute` resources centrally inside dedicated `namespace: gateway-system`, paired with explicit service-scoped `ReferenceGrant` resources (`gateway.networking.k8s.io/v1beta1`) in each target backend namespace (`argocd`, `longhorn-system`, `argo-workflows`, `seaweedfs`, `forecastle`). Verifies end-to-end TLS 1.3 and port `80`→`443` redirect on staging VIP `10.10.10.19` (`curl --resolve`) before touching live traffic, then swaps `10.10.10.18` (`gateway-lb-pool`) onto `Gateway/homelab-gateway` and prunes `ingress-nginx` + `ingress-routes`.
* *(Rejected: Option B — Direct in-place cutover on `10.10.10.18` with a North-South blackout window).*

### Decision 5: LAN-Only Service Discovery Portal Engine at `https://lab.nkester.com` (DoD #7) — **Option B Locked**
* **Selected: Option B — `stakater/Forecastle` (`Apache-2.0`, Official Stakater Helm Chart)**
  * Deploys `stakater/forecastle` via native ArgoCD Helm (`https://stakater.github.io/stakater-charts`) in namespace `forecastle` at `https://lab.nkester.com` as a pure, zero-credential launch surface (leaving all metrics/telemetry strictly to Epic 5.1 Prometheus & Grafana). Hardened with `runAsNonRoot: true`, `readOnlyRootFilesystem: true`, minimal read-only RBAC (`namespaces`, `services`, `httproutes` only), `Referrer-Policy: no-referrer`, and local/inline icons only (zero outbound third-party CDN/maintainer calls).
* *(Rejected: Option A — `gethomepage/homepage`, avoiding downstream API credential aggregation, Next.js SSRF surface, and third-party widget/icon exposure).*

---

## 4. Pre-Execution Security Screening & Risk Disposition Matrix (`/security-screening`)

Audited by **`Auditor` (`Gemini 4 Carbon`)** prior to Phase 1 execution, annotated with user risk decisions and resulting residual risk levels:

| Row | Security Domain | Initial Severity | Plan / Manifest Target | Vulnerability Summary | User Decision & Declarative Remediation | Resulting Risk Level |
| :---: | :--- | :---: | :--- | :--- | :--- | :---: |
| **1** | **4. Network, DNS & TLS Exposure** | `HIGH` | Phase 5 (`longhorn.lab.nkester.com`) | `longhorn-frontend:80` has no native login; exposing it on LAN VIP `10.10.10.18` permits unauthenticated UI access from local VLAN 1/10 clients. | **Risk Accepted (Interim LAN-Only) + Scheduled in Epic 5:** Unauthenticated local-LAN attacker deemed unlikely on private home network; added **Feature 5.5 (`Gateway Authentication & Identity Proxy — Cilium ExternalAuth`)** to [HomeLab_Project_Roadmap.csv](../HomeLab_Project_Roadmap.csv) to enforce ESO-backed Basic-Auth / forward-auth across `Longhorn` and `Forecastle`. | **`LOW`** *(Accepted Interim LAN Risk → Tracked to Feature 5.5)* |
| **2** | **2. IAM, RBAC & Gateway Trust** | `HIGH` | Phase 5 (`Gateway/homelab-gateway` `allowedRoutes`) | `allowedRoutes.namespaces.from: All` allows any namespace with `httproutes` write RBAC to claim `lab.nkester.com` or `*.lab.nkester.com` hostnames/paths. | **Remediated — Locked Option 2B (`from: Same` + Explicit `ReferenceGrant`):** All `Gateway` listeners enforce `allowedRoutes.namespaces.from: Same` so *only* `namespace: gateway-system` can define North-South `HTTPRoute` hostnames. Each target backend namespace (`argocd`, `longhorn-system`, `argo-workflows`, `seaweedfs`, `forecastle`) declares an explicit `ReferenceGrant` scoped to its exact backend `Service` name, and `forecastle.stakater.com/group` organizes portal UI grouping. | **`LOW` (`PASS`)** |
| **3** | **5. IaC & GitOps State Safety** | `HIGH` | Decision 2 & Phase 3 (`Cilium` / `ArgoCD` plane boundary) | Placing privileged `Cilium` (`SYS_ADMIN`/`NET_ADMIN`) & `ArgoCD` in `/argocd/apps/` with `ignore_changes` creates privilege-escalation, circular CNI deadlock, and blind drift risks. | **Remediated — Locked Decision 2 Option B:** `helm_release.cilium` and `helm_release.argocd` remain strictly in Plane 1 OpenTofu (`infrastructure/bootstrap/main.tf`, `homelab-bootstrap` state) with zero `ignore_changes` masking. | **`LOW` (`PASS`)** |
| **4** | **2. IAM, RBAC & CI Blast Radius** | `HIGH` | Phase 3 & 4 (`gitlab-runner-deployment.yaml`, `gitlab-runner-rbac.yaml`) | Spawned CI build pods inherit `service_account = "gitlab-runner"` (`secrets` R/W in `gitlab-runner` + root container), and `Role/workflow-submitter` allows mutating `workflowtemplates`. | **Remediated in Phase 3:** Bind `[runners.kubernetes] service_account` to dedicated zero-privilege `ServiceAccount/gitlab-runner-job` (`automountServiceAccountToken: false`), upgrade `gitlab-runner` image with `runAsNonRoot: true`, tighten `Role/gitlab-runner-role`, and strip `update`/`patch`/`delete` on `workflowtemplates` from `Role/workflow-submitter`. | **`LOW` (`PASS`)** |
| **5** | **4. Network & East-West Encryption** | `MEDIUM` | Phase 3 (`helm_release.cilium` & `argo-workflows` `server.secure: false`) | Cleartext East-West HTTP between `cilium-envoy`, `argocd-server:80`, `argo-workflows-server:2746`, and `seaweedfs-s3:8333` traverses physical switch `TL-SG108E`. | **Remediated in Phase 3:** Enable **Cilium Transparent WireGuard Encryption** (`encryption.enabled: true`, `encryption.type: wireguard`) in `helm_release.cilium` (`routingMode: native`, kernel `CONFIG_WIREGUARD` on Talos), encrypting 100% of cross-node pod traffic on UDP `51871`, and point `.gitlab-ci.yml` strictly at `https://workflows.lab.nkester.com`. | **`LOW` (`PASS`)** |
| **6** | **3. Container & OPSEC Surface** | `MEDIUM` | Decision 5 & Phase 6 (Service Portal) | `Homepage` aggregates downstream API tokens in a Next.js SSR proxy; external icon CDN URLs leak internal app inventory & `Referer` headers to third parties. | **Remediated — Locked Decision 5 Option B (`stakater/Forecastle`):** Zero-credential static launcher (`runAsNonRoot: true`, `readOnlyRootFilesystem: true`, minimal read-only `ClusterRole` on `namespaces`/`services`/`httproutes`), `Referrer-Policy: no-referrer` response header, and local/inline icons only. | **`LOW` (`PASS`)** |
| **7** | **4. Network & DoS Resilience** | `MEDIUM` | Phase 3 (`cilium-envoy`) & Phase 5 (`seaweedfs-s3-httproute.yaml`) | Unbounded S3 upload streams on shared `cilium-envoy` DaemonSet without explicit memory limits/timeouts risk OOMing Gateway routing on 8 GB–12 GB nodes. | **Remediated in Phase 3 & Phase 5:** Declare explicit `envoy.resources` CPU/memory requests and limits in `helm_release.cilium` and explicit request `timeouts` on `seaweedfs-s3-httproute.yaml`. | **`LOW` (`PASS`)** |
| **8** | **3. Container & Pod Hardening** | `MEDIUM` | Phase 3 (`SeaweedFS`) & Phase 7 (Smoke Suite) | Workloads can schedule onto `controlplane-1` (`allow_scheduling = true`); missing `automountServiceAccountToken: false`, `fsGroupChangePolicy`, and isolated smoke namespace. | **Remediated in Phase 3 & Phase 7:** Set `automountServiceAccountToken: false` on all SeaweedFS and smoke-test pods, add `fsGroupChangePolicy: "OnRootMismatch"` to SeaweedFS, and isolate `Service/orsa-smoke-fn` inside `namespace: platform-smoke-test` (never `default`) with pinned tags. | **`LOW` (`PASS`)** |
| **9** | **3. Supply-Chain Integrity** | `LOW` | Phase 2, 3 & 4 (Remote GitHub Raw YAML URLs) | Raw `github.com/.../releases/download/...` URLs lack digest immutability and create external GitHub availability coupling during DR. | **Remediated in Phase 3 & Phase 4:** Vendor SHA-256-verified Gateway API CRD YAML into `infrastructure/networking/gateway-crds/` and deploy `knative-operator` via official Helm repository `https://knative.github.io/operator`. | **`INFO` (`PASS`)** |
| **10** | **1. Zero-Token-in-Git & IaC State** | `INFO` | Plan-Wide (`init-state.sh`, `cloud-gcp`, `wildcard-certificate.yaml`) | Baseline state & secret hygiene audit. | **Verified Compliant:** Hard-pinned `STATE_NAME` in both OpenTofu modules, immutable `talos_machine_secrets` `v1.13.7` contract, zero tokens in Git, and RFC 1918-only DNS records with zero service enumeration in public CT logs. | **`INFO` (`PASS`)** |

### 4.1 Row 2 Architectural Rationale: Why Option 2B (`from: Same` + Per-Service `ReferenceGrant`) Was Selected Over `from: Selector`

1. **Eliminates Silent Namespace-Label `404` Traps in Epic 5/6:** Unlike `from: Selector` (which silently rejects `HTTPRoute`s with `NotAllowedByListeners` whenever ArgoCD `CreateNamespace=true` or OpenTofu `helm_release.argocd` creates an unlabeled namespace), `from: Same` requires zero custom namespace labels.
2. **Eliminates Multi-Listener `sectionName` Noise:** Centralizing `HTTPRoute`s inside `gateway-system` avoids splitting port `:443` across namespace-scoped sub-listeners.
3. **Strongest Cryptographic & Hostname Boundary:** Zero workload, CI (`gitlab-runner`), serverless (`knative-serving`), or analytics (`kubeflow`) namespaces can ever attach routes or hijack `*.lab.nkester.com` / `lab.nkester.com` hostnames—only manifests committed to `infrastructure/networking/gateway/` (`gateway-system`) can bind North-South routes, while each backend namespace explicitly consents via a named `ReferenceGrant` (`to: [{group: "", kind: Service, name: <exact-service-name>}]`). Forecastle card grouping is controlled declaratively via `forecastle.stakater.com/group` annotations on each `HTTPRoute`.

---

## 5. Phased Action Plan (Mapped to DoD #1–#7)

### Phase 1: Read-Only Pre-Flight Telemetry, Version Pinning & Schema Audit
* **Maps to DoD #1–#7 (Prerequisite):** Capture live node/OS/Kubernetes versions, Longhorn disk/replica health, and exact latest upstream chart/release tags (`siderolabs/talos` `0.12.0`, Talos `v1.14.x`, Cilium, ArgoCD, ESO, Argo Workflows, Knative Operator, SeaweedFS, Forecastle, GitLab Runner) prior to authoring any HCL or YAML.
* **Proposed Changes:** None (strictly read-only inspection).
* **Validation Block (Phase 1):**

Verify local workstation CLI binaries (`tofu`, `talosctl`, `kubectl`, `helm`, `gcloud`):
```bash
for bin in tofu talosctl kubectl helm gcloud; do printf "%-10s -> %s\n" "$bin" "$(command -v "$bin" || echo MISSING)"; done
```

Verify live Kubernetes node versions, OS images, and Talos member health:
```bash
kubectl get nodes -o wide
```

```bash
talosctl --nodes 10.10.10.51,10.10.10.52,10.10.10.53 version
```

Verify all Longhorn volumes are `healthy` (and check whether detached Feature 4.3 MinIO PVCs remain):
```bash
kubectl get volumes.longhorn.io -n longhorn-system -o custom-columns=NAME:.metadata.name,SIZE:.spec.size,STATE:.status.state,ROBUSTNESS:.status.robustness
```

Verify current ArgoCD application sync/health baseline across all active waves:
```bash
kubectl get applications -n argocd
```

Query upstream Helm repositories for exact latest stable chart & app versions (`cilium`, `argo-cd`, `argo-workflows`, `external-secrets`, `seaweedfs`, `knative-operator`, `forecastle`):
```bash
helm repo add cilium https://helm.cilium.io && helm repo add argo https://argoproj.github.io/argo-helm && helm repo add external-secrets https://charts.external-secrets.io && helm repo add seaweedfs https://seaweedfs.github.io/seaweedfs/helm && helm repo add knative-operator https://knative.github.io/operator && helm repo add stakater https://stakater.github.io/stakater-charts && helm repo update >/dev/null && for c in cilium/cilium argo/argo-cd argo/argo-workflows external-secrets/external-secrets seaweedfs/seaweedfs knative-operator/knative-operator stakater/forecastle; do helm search repo "$c" --max-col-width 80 | head -n 2; done
```

---

### Phase 2: Plane 1 Bare-Metal Talos Upgrade (`Decision 1: Option A`) & Cloud DNS Apex Record via OpenTofu
* **Maps to DoD #1 & DoD #7 Prerequisite:** *All 3 Talos nodes upgraded declaratively via OpenTofu with zero cluster quorum loss, plus `lab.nkester.com.` apex `A` record provisioned in Cloud DNS.*
* **Proposed Changes:**
  * **`infrastructure/cloud-gcp/main.tf` [MODIFY]** (`STATE_NAME="homelab-cloud-gcp"`)
    * **What it does:** Adds `resource "google_dns_record_set" "lab_apex"` mapping `lab.nkester.com.` (`type = "A"`, `ttl = 300`) to `var.ingress_vip` (`10.10.10.18`).
    * **Why it is needed:** Wildcard `*.lab.nkester.com.` does not match the zone apex per RFC 4592; required so `https://lab.nkester.com` (DoD #7) resolves zero-config across VLAN 1 Wi-Fi and VLAN 10 Ethernet.
  * **`infrastructure/bootstrap/main.tf`, `variables.tf`, `terraform.tfvars` [MODIFY]** (`STATE_NAME="homelab-bootstrap"`)
    * **What it does:** Implements **Decision 1 (Option A)**:
      1. Upgrades `siderolabs/talos` provider from `0.12.0-alpha.5` to `0.12.0` GA.
      2. Declares `talos_image_factory_schematic` resources (`controlplane`: `siderolabs/iscsi-tools`, `siderolabs/util-linux-tools`; `worker`: adds `siderolabs/realtek-firmware`) instead of opaque hardcoded hex strings.
      3. Preserves `talos_machine_secrets.this.talos_version = "v1.13.7"` (zero PKI churn) while migrating `talos_machine_configuration_apply` → `talos_machine` targeting the verified Talos `v1.14.x` Image Factory installer URL and retaining Kubernetes `v1.36.x`.
      4. Applies node upgrades sequentially (`-parallelism=1` / per-node `-target`: `controlplane-1` → Longhorn `ROBUSTNESS=healthy` gate → `worker-1` → Longhorn `ROBUSTNESS=healthy` gate → `worker-2`).
    * **Why it is needed:** Satisfies **DoD #1** via pure OpenTofu state governance with zero `etcd` or Longhorn 2-replica block quorum loss.
* **Validation Block (Phase 2):**

Verify Cloud DNS apex `lab.nkester.com` resolves to `10.10.10.18`:
```bash
dig lab.nkester.com A +short
```

Verify OpenTofu `homelab-bootstrap` plan reports `0` drift and `0 to destroy` post-upgrade:
```bash
cd infrastructure/bootstrap && ./init-state.sh >/dev/null && tofu plan
```

Verify all 3 Talos nodes report `Ready` on Talos `v1.14.x` with zero quorum loss:
```bash
talosctl health --nodes 10.10.10.51
```

```bash
kubectl get nodes -o wide
```

Verify all Longhorn volumes rebuilt replicas and report `ROBUSTNESS=healthy`:
```bash
kubectl get volumes.longhorn.io -n longhorn-system -o custom-columns=NAME:.metadata.name,STATE:.status.state,ROBUSTNESS:.status.robustness
```

---

### Phase 3: Plane 1 Core Helm Upgrades (`Cilium` + WireGuard + Gateway API, `ArgoCD`) & Plane 2 Operator/Security Remediation (`ESO`, `SeaweedFS`, `Argo Workflows`, `GitLab Runner`)
* **Maps to DoD #3, DoD #6 (Part 1) & Security Rows 3, 4, 5, 7, 8, 9:** *Core Helm charts (`Cilium`, `ArgoCD`, `ESO`) audited and upgraded, transparent WireGuard East-West encryption enabled, `SeaweedFS` and `gitlab-runner` hardened, and `argo-workflows` migrated off `quick-start-minimal.yaml` with `ttlStrategy` GC enforced.*
* **Proposed Changes:**
  * **`argocd/apps/gateway-api-crds.yaml` & `infrastructure/networking/gateway-crds/` [NEW]** (`sync-wave: "-1"`, `ServerSideApply=true`)
    * **What it does:** Vendors the SHA-256-verified upstream Kubernetes Gateway API CRD bundle (`GatewayClass`, `Gateway`, `HTTPRoute`, `GRPCRoute`, `ReferenceGrant`, `TLSRoute`, `BackendTLSPolicy`) locally in Git (Row 9) and reconciles it at Sync Wave `-1` *before* Cilium enables `gatewayAPI.enabled: true` (also referenced in `main.tf` bootstrap order for DR parity).
    * **Why it is needed:** Eliminates mutable external raw-GitHub CRD dependencies and prevents the `cilium-operator` `TLSRoute` informer crash loop.
  * **Plane 1 `helm_release.cilium` & `helm_release.argocd` Upgrade in `infrastructure/bootstrap/main.tf` [MODIFY]** (`Decision 2: Option B`)
    * **What it does:**
      1. Upgrades `helm_release.cilium` (`1.15.5` → latest verified `1.19.x`/`1.20.x` stable) strictly in Plane 1 OpenTofu with `gatewayAPI.enabled: true`, LoadBalancer mode (`hostNetwork.enabled: false`), **transparent East-West WireGuard encryption (`encryption.enabled: true`, `encryption.type: wireguard` — Row 5)**, explicit **`envoy.resources` requests/limits (Row 7)**, and Talos-compliant capabilities (omitting `SYS_MODULE`).
      2. Upgrades `helm_release.argocd` (`6.7.18` → latest verified `9.x`/`10.x` `v3.x` stable) strictly in Plane 1 OpenTofu with `crds.install = true` and `server.extraArgs = ["--insecure"]`.
    * **Why it is needed:** Preserves the [ADR-0010](../adr/0010-plane-1-remote-state-and-hardware-consolidation.md) Plane 1 privilege boundary (Row 3), encrypts all cross-node pod traffic across `TL-SG108E` (protecting East-West `argocd`, `argo-workflows`, `seaweedfs-s3`, and `Longhorn` replication streams), activates `GatewayClass/cilium`, and fixes the K8s `v1.36` `.status.terminatingReplicas` schema diff skew.
  * **`argocd/apps/external-secrets-operator.yaml` & All 4 ESO Manifests [MODIFY]**
    * **What it does:** Upgrades `external-secrets` (`0.10.3` → verified `2.x`, `ServerSideApply=true`, `installCRDs: true`) and updates `secret-store.yaml`, `clouddns-external-secret.yaml`, `s3-external-secret.yaml`, and `argo-s3-external-secret.yaml` from `external-secrets.io/v1beta1` to `external-secrets.io/v1`.
    * **Why it is needed:** Eliminates deprecated `v1beta1` CRD debt across all cluster secret stores and `ExternalSecret` consumers.
  * **`argocd/apps/seaweedfs.yaml` [MODIFY]** (Row 8)
    * **What it does:** Audits latest `seaweedfs` chart patch and explicitly declares `automountServiceAccountToken: false`, `podSecurityContext` (`runAsNonRoot: true`, `runAsUser: 1000`, `runAsGroup: 1000`, `fsGroup: 1000`, `fsGroupChangePolicy: "OnRootMismatch"`, `seccompProfile.type: RuntimeDefault`), and `containerSecurityContext` (`allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`) across `master`, `volume`, `filer`, and `s3`.
    * **Why it is needed:** Satisfies **DoD #3**, safely migrates root-owned Feature 4.3 PVC file ownership to UID/GID `1000`, and strips unused Kubernetes API tokens from storage pods co-located on `controlplane-1`.
  * **`argocd/apps/argo-workflows.yaml`, `argocd/apps/argo-workflows-config.yaml` [NEW] & `infrastructure/bootstrap/argo-workflows/` [REFACTOR]**
    * **What it does:**
      1. Converts `argocd/apps/argo-workflows.yaml` (Sync Wave `0`) to native ArgoCD Helm (`https://argoproj.github.io/argo-helm`, chart `argo-workflows`, `crds.install: true`, `ServerSideApply=true`) with `server.authModes: ["client"]`, `server.secure: false` (protected East-West by Cilium WireGuard), `controller.workflowNamespaces: ["argo-workflows"]`, `useDefaultArtifactRepo: true` targeting `seaweedfs-s3.seaweedfs.svc.cluster.local:8333` (`bucket: argo-artifacts`, `region: homelab-local`, `argo-workflows-s3-creds`), hardened non-root `securityContext`, and global `controller.workflowDefaults` enforcing `ttlStrategy` (`secondsAfterSuccess: 3600`, `secondsAfterFailure: 86400`) + `podGC.strategy: OnWorkflowSuccess`.
      2. Moves companion resources (`argo-s3-external-secret.yaml`, `gitlab-runner-rbac.yaml`, `dag-workflow-template.yaml`, `knative-trigger-workflow-template.yaml`) into Sync Wave `1` `argocd/apps/argo-workflows-config.yaml`, strips `update`/`patch`/`delete` on `workflowtemplates` from `Role/workflow-submitter` (Row 4), and deletes obsolete patch files (`artifact-repositories-patch.yaml`, `workflow-controller-configmap-patch.yaml`) plus orphaned `test-dag-workflow.yaml` (DoD #6).
    * **Why it is needed:** Completes **DoD #3** and **DoD #6** via the decoupled 2-App Native Helm pattern while closing the `WorkflowTemplate` tampering finding.
  * **`infrastructure/bootstrap/gitlab-runner/gitlab-runner-deployment.yaml` [MODIFY]** (Row 4)
    * **What it does:** Adds a dedicated zero-privilege `ServiceAccount/gitlab-runner-job` (`automountServiceAccountToken: false`), binds `[runners.kubernetes] service_account = "gitlab-runner-job"` so spawned CI jobs no longer inherit the runner manager's `Role/gitlab-runner-role` (`secrets` access), upgrades `gitlab/gitlab-runner` from `alpine-v16.11.0` to a supported `alpine-v17.x`/`v18.x` release, and enforces `runAsNonRoot: true`.
    * **Why it is needed:** Eliminates CI build-pod exfiltration of `Secret/gitlab-runner-secret` prior to introducing Phase 4 pipeline validation jobs.
* **Validation Block (Phase 3):**

Verify `GatewayClass/cilium` reports `ACCEPTED=True` and Cilium + Envoy DaemonSets are `Running`/`Ready`:
```bash
kubectl get gatewayclass cilium
```

```bash
kubectl get pods -n kube-system -l app.kubernetes.io/part-of=cilium -o wide
```

Verify Cilium Transparent WireGuard Encryption (`Encryption: Wireguard`, `Peers: 2`) is active across all 3 nodes:
```bash
for pod in $(kubectl get pods -n kube-system -l k8s-app=cilium -o name); do echo "=== $pod ==="; kubectl exec -n kube-system "$pod" -c cilium-agent -- cilium-dbg encrypt status; done
```

Verify all ArgoCD applications (`external-secrets-operator`, `seaweedfs`, `argo-workflows`, `argo-workflows-config`, `gitlab-runner`) report `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd
```

Verify all `ClusterSecretStore` and `ExternalSecret` objects report `SecretSynced` / `Ready=True` on `external-secrets.io/v1`:
```bash
kubectl get clustersecretstore,externalsecret -A
```

Verify SeaweedFS pods run non-root (`runAsNonRoot=true`) with `automountServiceAccountToken=false`:
```bash
kubectl get pods -n seaweedfs -o custom-columns=NAME:.metadata.name,NON_ROOT:.spec.securityContext.runAsNonRoot,AUTOMOUNT_SA:.spec.automountServiceAccountToken,SECCOMP:.spec.securityContext.seccompProfile.type
```

---

### Phase 4: Knative Lifecycle Upgrade (`Decision 3: Option A`) & `.gitlab-ci.yml` Refactoring
* **Maps to DoD #2 & DoD #6:** *Knative Operator & Serving upgraded to `v1.24.x` with zero `v1` `Endpoints` deprecation warnings; permanent `knative-test-service` pruned and `.gitlab-ci.yml` dummy auto-trigger replaced.*
* **Proposed Changes:**
  * **`argocd/apps/knative-test-service.yaml` & `infrastructure/serverless/knative/test-service/` [DELETE]**
    * **What it does:** Prunes the permanent Epic 3 `helloworld-go` demo service from `default` via GitOps, followed sequentially by tearing down legacy `v1.14.0` `knative-serving` and `knative-operator`.
    * **Why it is needed:** Satisfies **DoD #6** and clears legacy `v1.14.0` webhooks prior to fresh `v1.24.x` installation.
  * **`argocd/apps/knative-operator.yaml` [MODIFY], `infrastructure/serverless/knative/operator/` [DELETE], & `infrastructure/serverless/knative/serving/knative-serving-cr.yaml` [MODIFY]**
    * **What it does:** Switches `argocd/apps/knative-operator.yaml` (Sync Wave `1`) to native ArgoCD Helm (`https://knative.github.io/operator`, chart `knative-operator` `v1.24.x`, Row 9) and reconciles `KnativeServing` (`spec.version: "1.24"`, `kourier` enabled on `10.10.10.17`, `domain: fn.lab.nkester.com`) at Sync Wave `2`.
    * **Why it is needed:** Satisfies **DoD #2**—migrates Knative networking reconcilers to `discovery.k8s.io/v1` `EndpointSlice` and eliminates `v1 Endpoints is deprecated in v1.33+` warnings.
  * **`.gitlab-ci.yml` [MODIFY]** (DoD #6 & Row 5)
    * **What it does:** Removes the dummy `units-test` echo job, removes automatic `dag-workflow` submission on every push to `main`/`argocd-deploy`, and removes `curl -k`, replacing them with:
      1. A read-only `kustomize-validate` lint job verifying repository Kustomize overlays cleanly on branches/MRs.
      2. An explicit `when: manual` (`allow_failure: false`) workflow dispatch job calling `https://workflows.lab.nkester.com` over verified Let's Encrypt TLS (no `-k`).
    * **Why it is needed:** Eliminates unrequested dummy DAG executions on every GitOps merge while preserving verified GitLab CI → Argo Workflows HTTPS orchestration.
* **Validation Block (Phase 4):**

Verify `knative-operator` and `knative-serving` report `Synced`/`Healthy` and `KnativeServing` reports `READY=True` on `v1.24.x`:
```bash
kubectl get knativeserving -n knative-serving
```

Verify Kourier retains deterministic Cilium VIP `10.10.10.17` and zero permanent demo `ksvc` resources exist:
```bash
kubectl get svc -n knative-serving kourier
```

```bash
kubectl get ksvc -A
```

Confirm **zero** `v1 Endpoints is deprecated` warnings in `knative-serving` controller logs:
```bash
kubectl logs -n knative-serving deploy/controller --tail=100 | grep -i "Endpoints is deprecated" || echo "ZERO_V1_ENDPOINTS_WARNINGS"
```

---

### Phase 5: Migrate Retired `ingress-nginx` to Cilium Gateway API & Decommission NGINX (`Decision 4: Option A`, [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md))
* **Maps to DoD #4 & Security Rows 1, 2, 7:** *Retired `ingress-nginx` migrated via staged `.19` → `.18` cutover to Cilium Gateway API (`HTTPRoute` + wildcard TLS in `gateway-system`) and cleanly decommissioned.*
* **Proposed Changes:**
  * **`infrastructure/networking/cert-manager/wildcard-certificate.yaml` [MODIFY]**
    * **What it does:** Provisions `Certificate/lab-nkester-com-wildcard` (`lab.nkester.com`, `*.lab.nkester.com`) into dedicated `namespace: gateway-system` (removing the legacy `ingress-nginx` copy once cutover completes).
    * **Why it is needed:** Decouples wildcard TLS Secret lifecycle from the retiring `ingress-nginx` namespace with zero cross-namespace Secret `ReferenceGrant`s.
  * **`infrastructure/networking/gateway/` (`gateway.yaml`, `http-redirect-route.yaml`, `argocd-httproute.yaml`, `longhorn-httproute.yaml`, `argo-workflows-httproute.yaml`, `seaweedfs-s3-httproute.yaml`, `reference-grants.yaml`, `kustomization.yaml`) & `argocd/apps/gateway-routes.yaml` [NEW]** (`sync-wave: "3"`, `ServerSideApply=true`)
    * **What it does:**
      1. Declares `Gateway/homelab-gateway` (`gatewayClassName: cilium`, namespace `gateway-system`) enforcing `allowedRoutes.namespaces.from: Same` on both port `80` (`301` HTTPS redirect) and port `443` (TLS 1.3 wildcard termination — Row 2B).
      2. Declares centralized `HTTPRoute` manifests in `namespace: gateway-system` for `argocd.lab.nkester.com` (`argocd/argocd-server:80`), `longhorn.lab.nkester.com` (`longhorn-system/longhorn-frontend:80` — interim LAN-only risk accepted per Row 1 pending Feature 5.5), `workflows.lab.nkester.com` (`argo-workflows/argo-workflows-server:2746`), and `s3.lab.nkester.com` (`seaweedfs/seaweedfs-s3:8333` with explicit request `timeouts` per Row 7), paired with exact service-named `ReferenceGrant` resources (`gateway.networking.k8s.io/v1beta1`) in `argocd`, `longhorn-system`, `argo-workflows`, and `seaweedfs`, and annotated with `forecastle.stakater.com/*` metadata (using `forecastle.stakater.com/group` and local/inline icons only per Row 6).
      3. Stages `Gateway/homelab-gateway` on `10.10.10.19` first for `curl --resolve` validation, then swaps `infrastructure/networking/cilium-lb-ipam.yaml` (`ingress-nginx-lb-pool` → `gateway-lb-pool` pinning `10.10.10.18` to `gateway-system/cilium-gateway-homelab-gateway`).
    * **Why it is needed:** Delivers zero-downtime migration onto Cilium Gateway API while preventing any workload namespace from claiming North-South hostnames.
  * **`argocd/apps/ingress-nginx.yaml`, `argocd/apps/ingress-routes.yaml`, & `infrastructure/networking/ingress/` [DELETE]**
    * **What it does:** Cleanly prunes all legacy `Ingress` resources, the `ingress-nginx` Helm release, and namespace `ingress-nginx`.
    * **Why it is needed:** Completes **DoD #4** and [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md).
* **Validation Block (Phase 5):**

Verify `Gateway/homelab-gateway` reports `PROGRAMMED=True` on Cilium VIP `10.10.10.18`, all `HTTPRoute`s in `gateway-system` report `Accepted=True` / `ResolvedRefs=True`, and per-service `ReferenceGrant`s are active:
```bash
kubectl get gateway,httproute -n gateway-system
```

```bash
kubectl get referencegrant -A
```

Verify HTTP→HTTPS `301` redirect and trusted Let's Encrypt TLS across all 4 migrated routes (`200` on UIs, `403` SigV4 gate on S3):
```bash
for url in https://argocd.lab.nkester.com https://longhorn.lab.nkester.com https://workflows.lab.nkester.com https://s3.lab.nkester.com; do printf "%-38s -> HTTP %s\n" "$url" "$(curl -s -o /dev/null -w '%{http_code}' "$url")"; done
```

Verify `ingress-nginx` namespace and all legacy `Ingress` objects are purged:
```bash
kubectl get ns ingress-nginx || echo "INGRESS_NGINX_DECOMMISSIONED"
```

```bash
kubectl get ingress -A
```

---

### Phase 6: Deploy LAN-Only Service Discovery Launchpad (`stakater/Forecastle`) at `https://lab.nkester.com` (`Decision 5: Option B`)
* **Maps to DoD #7 & Security Rows 2B, 6:** *LAN-only service discovery portal (`Forecastle`) deployed at `https://lab.nkester.com` with automated Kubernetes `HTTPRoute` discovery.*
* **Proposed Changes:**
  * **`argocd/apps/forecastle.yaml` [NEW] & `infrastructure/networking/gateway/forecastle-httproute.yaml` [NEW]** (`sync-wave: "3"`, `ServerSideApply=true`)
    * **What it does:** Deploys `stakater/forecastle` via native ArgoCD Helm (`https://stakater.github.io/stakater-charts`) in namespace `forecastle` with:
      1. Hardened pod/container `securityContext` (`runAsNonRoot: true`, `runAsUser: 1000`, `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`) and explicit CPU/memory requests/limits.
      2. Least-privilege read-only RBAC restricted to `gateway-system` (`namespaceSelector: { any: false, matchNames: ["gateway-system"] }`, `get`/`list`/`watch` strictly on `namespaces`, `services`, and `gateway.networking.k8s.io/httproutes`—omitting `secrets`, `pods`, `ingresses`, and OpenShift `routes`).
      3. Centralized `HTTPRoute/forecastle` in `namespace: gateway-system` (`allowedRoutes.namespaces.from: Same`) paired with an explicit `ReferenceGrant` in `namespace: forecastle` targeting `Service/forecastle`, binding `https://lab.nkester.com` (`10.10.10.18` RFC 1918 LAN-only VIP) with `ResponseHeaderModifier` injecting `Referrer-Policy: no-referrer` and inline/local icons on discovered apps so zero requests ever contact external CDNs or maintainers.
    * **Why it is needed:** Satisfies **DoD #7** with a zero-credential, Apache-2.0 launchpad ready for Feature 5.5 Gateway Authentication.
* **Validation Block (Phase 6):**

Verify `forecastle` ArgoCD application, pod security posture, `ReferenceGrant`, and `HTTPRoute` acceptance:
```bash
kubectl get application -n argocd forecastle
```

```bash
kubectl get pods,svc,referencegrant -n forecastle -o wide
```

```bash
kubectl get httproute -n gateway-system forecastle
```

Verify `https://lab.nkester.com` resolves to `10.10.10.18`, serves HTTP/2 `200` over trusted Let's Encrypt TLS, and emits `Referrer-Policy: no-referrer`:
```bash
curl -sI https://lab.nkester.com | grep -iE "^HTTP/|referrer-policy"
```

---

### Phase 7: Declarative End-to-End Post-Upgrade Platform Smoke Tests (Isolated Namespace)
* **Maps to DoD #5 & Security Row 8:** *End-to-end smoke tests (`Longhorn`, `S3`, `HTTPS Gateway`, `Argo Workflows -> Knative` scale-to-zero) pass post-upgrade.*
* **Proposed Changes:**
  * **`infrastructure/validation/feature-4-4-smoke/` & `argocd/apps/platform-smoke-test.yaml` [NEW — Temporary Validation App]** (`sync-wave: "4"`, `prune: true`, `ServerSideApply=true`)
    * **What it does:** Deploys an ephemeral, self-pruning multi-subsystem validation suite with `automountServiceAccountToken: false` and non-root `securityContext` enforced on every pod:
      1. **Longhorn CSI Block Smoke (`namespace: platform-smoke-test`):** `1Gi` RWO `PersistentVolumeClaim` (`StorageClass: longhorn`) mounted by a pinned BusyBox `Job` writing and SHA-256-verifying replicated block data across WireGuard-encrypted nodes.
      2. **Knative Scale-to-Zero Smoke Target (`namespace: platform-smoke-test`):** Ephemeral hardened Knative `Service/orsa-smoke-fn` (`scale-to-zero-pod-retention-period: "15s"`, pinned immutable image tag, `automountServiceAccountToken: false`, isolated completely out of `default` per Row 8).
      3. **Argo Workflows → SeaweedFS S3 + Knative Trigger DAG (`Workflow/platform-lifecycle-smoke` in `argo-workflows`):** Step 1 (`s3-producer`) uploads a SHA-256-stamped artifact to `seaweedfs-s3:8333/argo-artifacts`; Step 2 (`s3-consumer-and-knative-trigger`) downloads and verifies the S3 artifact checksum *and* invokes `http://orsa-smoke-fn.platform-smoke-test.svc.cluster.local`, waking `orsa-smoke-fn` from `0` → `1` replica over `EndpointSlice` + WireGuard routing while confirming controller `ttlStrategy` inheritance.
    * **Why it is needed:** Empirically proves **DoD #5** across every upgraded layer via pure GitOps without imperative mutations, then prunes cleanly on Git deletion.
* **Validation Block (Phase 7):**

Verify Longhorn smoke `Job` completes (`1/1`) in `platform-smoke-test` and `Workflow/platform-lifecycle-smoke` reaches `Succeeded` with `ttlStrategy` populated:
```bash
kubectl get job,ksvc -n platform-smoke-test
```

```bash
kubectl get workflow -n argo-workflows platform-lifecycle-smoke -o custom-columns=NAME:.metadata.name,STATUS:.status.phase,TTL_SUCCESS:.spec.ttlStrategy.secondsAfterSuccess
```

Inspect smoke workflow logs confirming S3 SHA-256 roundtrip parity and HTTP `200` cold-start response from `orsa-smoke-fn`:
```bash
kubectl logs -n argo-workflows -l workflows.argoproj.io/workflow=platform-lifecycle-smoke -c main
```

Wait >20 seconds and verify `orsa-smoke-fn` scales cleanly back to `0` pods in `platform-smoke-test`:
```bash
kubectl get pods -n platform-smoke-test -l serving.knative.dev/service=orsa-smoke-fn
```

Verify all 5 North-South HTTPS Gateway endpoints (`lab.nkester.com`, `argocd`, `longhorn`, `workflows`, `s3`) return expected status codes:
```bash
for host in lab.nkester.com argocd.lab.nkester.com longhorn.lab.nkester.com workflows.lab.nkester.com s3.lab.nkester.com; do printf "%-30s -> HTTP %s\n" "$host" "$(curl -s -o /dev/null -w '%{http_code}' "https://${host}")"; done
```

*(Delete `argocd/apps/platform-smoke-test.yaml` and `infrastructure/validation/feature-4-4-smoke/` via Git commit and verify clean automated pruning of `namespace/platform-smoke-test`).*

---

### Phase 8: Documentation, ADR & Epic 4 Closeout Re-Baseline (`Phase 8-B`)
* **Maps to Governance & Epic 4 Completion:** Isolated documentation batch (Core Invariant #7) reconciling living blueprints, ADRs, READMEs, and Epic 4 engineering logs prior to closeout `/security-screening` and `/retrospective`.
* **Proposed Changes:**
  * **`docs/adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md` [NEW]** & update [docs/adr/0012-ingress-tls-and-nginx-retirement.md](../adr/0012-ingress-tls-and-nginx-retirement.md) + [docs/adr/README.md](../adr/README.md)
    * **What it does:** Documents the completed Cilium Gateway API cutover (`gateway-system`), Cilium WireGuard transparent East-West encryption, `stakater/Forecastle` zero-credential launchpad at `https://lab.nkester.com`, and the Feature 5.5 Gateway Authentication roadmap follow-on.
    * **Why it is needed:** Preserves immutable ADR lineage bridging Epic 4 into Epic 5.
  * **Blueprint, Runbook & Inventory Re-Baseline:** Update [docs/README.md](../README.md), [docs/architecture/08-serverless-execution.md](../architecture/08-serverless-execution.md), [docs/architecture/09-ingress-and-tls.md](../architecture/09-ingress-and-tls.md), [infrastructure/bootstrap/README.md](../../infrastructure/bootstrap/README.md), [infrastructure/networking/README.md](../../infrastructure/networking/README.md), [argocd/apps/README.md](../../argocd/apps/README.md), [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md), and [docs/logs/epic-4.md](../logs/epic-4.md) *(plus `.agents/rules/` cleanup of the temporary `ServerSideDiff=true until ArgoCD is upgraded in Feature 4.4` note once ArgoCD `v3.x` native schema diffing is verified)*.
    * **What it does:** Re-baselines all version tables, replaces `ingress-nginx` diagrams/commands with Cilium Gateway API + WireGuard + `https://lab.nkester.com` Forecastle documentation, and records Feature 4.4 milestones in `docs/logs/epic-4.md`.
    * **Why it is needed:** Guarantees zero documentation drift prior to closing out Feature 4.4 and Epic 4.
* **Validation Block (Phase 8):**

Verify zero active `ingress-nginx` references remain under `argocd/` or `infrastructure/`:
```bash
git grep -n "ingress-nginx" argocd/ infrastructure/ || echo "ZERO_ACTIVE_INGRESS_NGINX_REFS"
```

Verify clean Git working tree prior to closeout `/security-screening`:
```bash
git status -sb
```

---

## 6. Gate Check Status — **APPROVED (Locked for `Builder` Phase 1 Execution)**

* **Decision 1 (Plane 1 Talos Upgrade):** **Locked — Option A** (`siderolabs/talos` `0.12.0` GA + `talos_machine` & `talos_image_factory_schematic`, sequential `-parallelism=1` rollout).
* **Decision 2 (`Cilium` & `ArgoCD` Helm Ownership):** **Locked — Option B** (Strict Plane 1 OpenTofu `main.tf` ownership per ADR-0010; zero `/argocd/apps/` duplication).
* **Decision 3 (Knative `v1.14` → `v1.24` Upgrade):** **Locked — Option A** (Clean GitOps tear-down & fresh `v1.24.x` re-bootstrap via official Helm repo).
* **Decision 4 (Cilium Gateway API Cutover & `allowedRoutes`):** **Locked — Option A + Row 2B (`from: Same` + Per-Service `ReferenceGrant`)** (Stage & test on `10.10.10.19` in `gateway-system` with centralized `HTTPRoute`s and backend `ReferenceGrant`s, then swap onto `10.10.10.18` and prune `ingress-nginx`).
* **Decision 5 (LAN Service Discovery Portal):** **Locked — Option B** (`stakater/Forecastle` via official Stakater Helm chart, zero credentials, `Referrer-Policy: no-referrer`, local/inline icons).
* **Security Rows 1–10:** **All Dispositioned & Integrated (`0` `CRITICAL` / `0` `HIGH` / `0` `MEDIUM` Residual Risks)** (**Feature 5.5** added to Roadmap for Row 1 Gateway Auth; Row 2B `from: Same` + `ReferenceGrant` locked; Cilium WireGuard East-West encryption added to Phase 3; `gitlab-runner` build-pod SA isolation, Envoy limits, isolated `platform-smoke-test` namespace, `automountServiceAccountToken: false`, and vendored Gateway API CRDs folded into Phases 3–7).
* **Hardware Pre-Flight Baseline:** **Confirmed** — zero physical disk, router (`ER605`), bridge (`Orbi`), or switch (`TL-SG108E`) changes since Feature 4.3 closeout.
