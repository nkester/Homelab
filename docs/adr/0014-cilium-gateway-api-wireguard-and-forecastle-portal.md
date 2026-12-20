# ADR-0014: Cilium Gateway API Cutover, WireGuard East-West Encryption & Forecastle Launchpad

* **Status:** Accepted
* **Date:** 2026-12-09
* **Author:** Neil Kester

## 1. Context
During **Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`)**, the bare-metal cluster completed its Plane 1/2/3 lifecycle upgrades (`Talos v1.14.6` / `Kubernetes v1.36.1`, `Cilium 1.20.5`, `ArgoCD 10.20.6` / `v3.6.4`, `ESO 2.15.0` `v1`, `SeaweedFS 4.57.0`, `Argo Workflows 2.0.21` / `v4.1.7`, and `Knative v1.24.0`). Three architectural requirements converged at this milestone:

1. **Fulfilling `kubernetes/ingress-nginx` Retirement ([ADR-0012](./0012-ingress-tls-and-nginx-retirement.md)):** Upstream archived `kubernetes/ingress-nginx` read-only in March 2026. Migrating off `Ingress` onto native **Cilium Gateway API** (`GatewayClass/cilium` backed by standalone Cilium Envoy) eliminates EOL exposure while unlocking native Gateway API `ExternalAuth` (`GEP-1494`) for **Feature 5.5**.
2. **Transparent East-West Encryption:** Moving `argo-workflows-server` to `secure: false` behind Gateway TLS termination (matching `argocd-server`, `longhorn-frontend`, and `seaweedfs-s3`) left pod-to-pod traffic traversing the physical LAN switch (`TL-SG108E`) in plaintext without node-level encryption.
3. **LAN-Only Service Discovery Launchpad (DoD #7):** Operators needed a single bookmarked entry point (`https://lab.nkester.com`) that discovers published cluster routes automatically without introducing API-token telemetry risk, external CDN/maintainer beacons, or cross-namespace RBAC sprawl.

## 2. Decision

1. **Cilium Gateway API in Dedicated `gateway-system` Namespace (`from: Same` + Per-Service `ReferenceGrant`):**
   * Vendor pinned Gateway API `v1.6.1` standard CRDs (`infrastructure/networking/gateway-crds/`, Sync Wave `-1`) and enable `gatewayAPI.enabled: true` with explicit Envoy memory/CPU bounds (`50m / 128Mi` requests, `512Mi` limit) in Plane 1 OpenTofu (`infrastructure/bootstrap/main.tf`).
   * Keep Plane 1 (`Cilium` + `ArgoCD`) strictly owned by OpenTofu `main.tf` per [ADR-0010](./0010-plane-1-remote-state-and-hardware-consolidation.md) (no duplicate `/argocd/apps/` ownership).
   * Deploy `Gateway/homelab-gateway` (`gatewayClassName: cilium`) in dedicated `namespace: gateway-system`, issuing `Certificate/lab-nkester-com-wildcard` (`lab.nkester.com`, `*.lab.nkester.com`) directly into `gateway-system` to avoid cross-namespace TLS Secret grants.
   * Enforce `allowedRoutes.namespaces.from: Same` on both HTTP (`:80` → `301` HTTPS redirect) and HTTPS (`:443`) listeners so workload namespaces cannot claim North-South hostnames. Centralize all `HTTPRoute` manifests in `gateway-system` paired with explicit per-service `ReferenceGrant` (`gateway.networking.k8s.io/v1beta1`) resources in each backend namespace (`argocd`, `longhorn-system`, `argo-workflows`, `seaweedfs`, `forecastle`).
   * Stage and validate `homelab-gateway` on `10.10.10.19` before atomically swapping `10.10.10.18` (`gateway-lb-pool`) and decommissioning `ingress-nginx` and all legacy `Ingress` manifests.

2. **Cilium WireGuard Transparent East-West Pod Encryption:**
   * Enable `encryption: { enabled: true, type: wireguard, nodeEncryption: false }` in `helm_release.cilium` (`1.20.5`), establishing a 3-node WireGuard mesh (`cilium_wg0`, `2` peers per node) that transparently encrypts all cross-node **pod-to-pod** traffic (Longhorn replication, Argo Workflows → SeaweedFS S3, and Knative Activator → user pods) at the kernel eBPF datapath layer. Because `cilium-envoy` runs with `hostNetwork: true` and `nodeEncryption` remains `false` (preserving control-plane stability), Gateway → backend hops traverse VLAN 10 plaintext until internal service TLS/mTLS is introduced in **Feature 5.4**.

3. **Zero-Credential LAN Launchpad via `stakater/Forecastle` (`Apache-2.0`) at `https://lab.nkester.com`:**
   * Publish apex `A` record `lab.nkester.com. -> 10.10.10.18` in `infrastructure/cloud-gcp/main.tf` (`homelab-cloud-gcp` state).
   * Deploy `stakater/forecastle` (`2.1.4` / `v2.0.3`) via native ArgoCD Helm (`argocd/apps/forecastle.yaml`) instead of `gethomepage/homepage` to eliminate telemetry API tokens, external icon/CDN requests, and cluster-wide Secret/Pod read access.
   * Restrict Forecastle discovery strictly to `namespaceSelector.matchNames: ["gateway-system"]` (`crdEnabled: false`), enforce non-root + `readOnlyRootFilesystem: true` pod hardening, use inline data-URI SVG icons only, and inject `Referrer-Policy: no-referrer` via `HTTPRoute` `ResponseHeaderModifier`.
   * Record **Feature 5.5 (`Gateway Authentication & Identity Proxy`)** on the roadmap to place Cilium Gateway API `ExternalAuth` in front of unauthenticated LAN UIs (`longhorn.lab.nkester.com`, `lab.nkester.com`).

## 3. Consequences
* **Positive:** Complete retirement of EOL `kubernetes/ingress-nginx`; centralized zero-trust North-South routing with explicit per-service `ReferenceGrant` blast-radius containment; transparent kernel-level WireGuard encryption for all East-West pod traffic; zero-credential, zero-external-beacon service discovery at `https://lab.nkester.com`; native `ExternalAuth` readiness for Feature 5.5.
* **Negative / Trade-Offs:** Adding a new external route requires a PR touching both `infrastructure/networking/gateway/` (`HTTPRoute`) and the backend namespace (`ReferenceGrant`), trading minor manifest boilerplate for strict hostname-hijacking prevention; enabling WireGuard on a live cluster requires a sequential node reboot to flush pre-WireGuard pod routing state.
