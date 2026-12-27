# Feature 5.1: LGTM Stack Deployment — Implementation Plan

Deploy a strictly FOSS, GitOps-managed full-stack observability plane (**Loki**, **Grafana**, **Tempo**, **Mimir**, **Prometheus Operator / `kube-prometheus-stack`**, and **Grafana Alloy**) split across a `restricted`-PSA core namespace (`namespace: monitoring`) and a `privileged`-PSA node-collector namespace (`namespace: monitoring-agents`), sized specifically for our 3-node bare-metal Talos Linux enclave (`40 GB` total RAM across `20 GB / 12 GB / 8 GB` nodes and rotational SATA HDDs). All long-term telemetry blocks (`Metrics`, `Logs`, `Traces`) offload over Cilium WireGuard East-West encryption to **SeaweedFS S3** (`region: homelab-local`) using dedicated least-privilege ESO-hydrated S3 IAM credentials (`Zero-Token-in-Git`), while North-South visualization exposes **`https://grafana.lab.nkester.com`** via **Cilium Gateway API** (`allowedRoutes.namespaces.from: Same` + explicit `ReferenceGrant` + `Forecastle` auto-discovery).

---

## 1. State Retrieval & Audit-Before-Write (ABW)

### Roadmap Alignment (`docs/HomeLab_Project_Roadmap.csv`)
* **Preceding Epic & Feature:** Epic 4 (`Core Infrastructure Services`) & Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`) — **`Done`** (tagged `v2.4.4` at `23feeaf`, merged to `Homelab_2026` at `0a459a0`).
* **Parent Epic:** Epic 5 (`Observability & Security Posture`) — **`In-progress`**
  * *Epic 5 DoD #1 Alignment:* `"1. Metrics, logs, and traces visible in Grafana"`
* **Active Feature:** Feature 5.1 (`LGTM Stack Deployment` — `"Loki, Grafana, Tempo, Mimir for full-stack observability."`) — **`In-progress`**
* **Downstream Feature 5.2 Security Tracking:** Updated **Feature 5.2 (`Network Policies`)** in [`docs/HomeLab_Project_Roadmap.csv`](../HomeLab_Project_Roadmap.csv) and [`README.md`](../../README.md) to explicitly track East-West `CiliumNetworkPolicy` telemetry API isolation across `monitoring` / `monitoring-agents` (**Section 5 Row 8**) and `ClusterSecretStore/gitlab-secret-store` `spec.conditions` namespace allowlisting (**Section 5 Row 11**).
* **Active Git Branch:** `17-feature-5-1-lgtm-stack-deployment` (clean baseline at `0a459a0`).
* **Authoritative Feature 5.1 Definition of Done (DoD) Criteria:**
  1. **DoD #1:** `Prometheus scraping all targets`
  2. **DoD #2:** `Grafana dashboards displaying cluster health`

### Existing Files Audited
* **Governance, Roadmap & Logs:** [`docs/HomeLab_Project_Roadmap.csv`](../HomeLab_Project_Roadmap.csv), [`docs/Retrospective.csv`](../Retrospective.csv), [`docs/hardware_inventory.csv`](../hardware_inventory.csv), [`README.md`](../../README.md), [`docs/README.md`](../README.md), [`docs/architecture/README.md`](../architecture/README.md), [`docs/adr/README.md`](../adr/README.md), [`docs/logs/README.md`](../logs/README.md), [`docs/logs/epic-4.md`](../logs/epic-4.md), [`docs/runbooks/cluster-access.md`](../runbooks/cluster-access.md), [`docs/implementation plans/feature_4-4_implementation_plan.md`](./feature_4-4_implementation_plan.md).
* **ADRs & Architecture Blueprints:** [`docs/adr/0010-plane-1-remote-state-and-hardware-consolidation.md`](../adr/0010-plane-1-remote-state-and-hardware-consolidation.md), [`docs/adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md`](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md), [`docs/adr/0013-seaweedfs-s3-architecture.md`](../adr/0013-seaweedfs-s3-architecture.md), [`docs/adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md`](../adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md), [`docs/architecture/05-distributed-storage.md`](../architecture/05-distributed-storage.md), [`docs/architecture/07-object-storage-foundation.md`](../architecture/07-object-storage-foundation.md), [`docs/architecture/09-ingress-and-tls.md`](../architecture/09-ingress-and-tls.md).
* **Plane 1 Bare-Metal IaC:** [`infrastructure/bootstrap/main.tf`](../../infrastructure/bootstrap/main.tf), [`infrastructure/bootstrap/terraform.tfvars`](../../infrastructure/bootstrap/terraform.tfvars).
* **Plane 2/3 GitOps Applications & Infrastructure:** [`argocd/apps/README.md`](../../argocd/apps/README.md), [`argocd/apps/argocd-crds.yaml`](../../argocd/apps/argocd-crds.yaml), [`argocd/apps/gateway-api-crds.yaml`](../../argocd/apps/gateway-api-crds.yaml), [`argocd/system-config/argocd-cm-patch.yaml`](../../argocd/system-config/argocd-cm-patch.yaml), [`argocd/apps/external-secrets-operator.yaml`](../../argocd/apps/external-secrets-operator.yaml), [`infrastructure/bootstrap/external-secrets/secret-store.yaml`](../../infrastructure/bootstrap/external-secrets/secret-store.yaml), [`argocd/apps/longhorn.yaml`](../../argocd/apps/longhorn.yaml), [`infrastructure/storage/README.md`](../../infrastructure/storage/README.md), [`argocd/apps/seaweedfs.yaml`](../../argocd/apps/seaweedfs.yaml), [`infrastructure/storage/seaweedfs/s3-external-secret.yaml`](../../infrastructure/storage/seaweedfs/s3-external-secret.yaml), [`argocd/apps/cert-manager.yaml`](../../argocd/apps/cert-manager.yaml), [`argocd/apps/argo-workflows.yaml`](../../argocd/apps/argo-workflows.yaml), [`argocd/apps/knative-serving.yaml`](../../argocd/apps/knative-serving.yaml), [`argocd/apps/gateway-routes.yaml`](../../argocd/apps/gateway-routes.yaml), [`argocd/apps/forecastle.yaml`](../../argocd/apps/forecastle.yaml), [`infrastructure/networking/gateway/kustomization.yaml`](../../infrastructure/networking/gateway/kustomization.yaml), [`infrastructure/networking/gateway/argocd-httproute.yaml`](../../infrastructure/networking/gateway/argocd-httproute.yaml), [`infrastructure/networking/gateway/forecastle-httproute.yaml`](../../infrastructure/networking/gateway/forecastle-httproute.yaml), [`infrastructure/networking/gateway/reference-grants.yaml`](../../infrastructure/networking/gateway/reference-grants.yaml).
* **ABW Directory Check:** Verified no existing `infrastructure/observability/` or `infrastructure/monitoring/` directory exists in the repository; `infrastructure/observability/` will be created cleanly without path collisions.

### Critical ABW Discoveries & Multi-Order Risk Traps

1. **Upstream Supply-Chain EOL Trap — `Promtail` Reached Official EOL on March 2, 2026:**
   * Grafana Labs officially ended all security patches, bug fixes, and support for `Promtail` on **March 2, 2026**. Proposing `Promtail` would introduce immediate unpatched EOL container debt. **Grafana Alloy** (`Apache-2.0`, official unified OpenTelemetry + Loki collector) replaces `Promtail` for both node pod-log tailing and in-cluster OTLP trace collection (**Decision 3: Option A**).
2. **Upstream Helm Repository Split — `grafana/helm-charts` → `grafana-community/helm-charts` Migration:**
   * In 2025–2026, Grafana Labs migrated open-source community Helm charts (**`loki`** `22.x`, **`tempo`** `3.x`, **`grafana`**, **`mimir-distributed`**) out of `https://grafana.github.io/helm-charts` (where legacy `grafana/loki` froze at `6.55.0` / GEL Enterprise scope) into **`https://grafana-community.github.io/helm-charts`**, while **`alloy`** (`1.17.x`) remains at `https://grafana.github.io/helm-charts` and **`kube-prometheus-stack` / `prometheus-operator-crds`** reside at `https://prometheus-community.github.io/helm-charts`. Referencing legacy `grafana/loki` or `grafana/tempo` URLs would pin deprecated chart trees.
3. **Four Talos Linux Scraping, Firewall & PSA Traps That Break DoD #1 (`Prometheus scraping all targets`):**
   * **`kube-proxy` Absence:** Cilium `1.20.5` runs `kubeProxyReplacement: true`; `kube-prometheus-stack` defaults `kubeProxy.enabled: true`, creating a permanently dead `DOWN` target unless `kubeProxy.enabled: false` is explicitly declared.
   * **Control-Plane `127.0.0.1` Default Bindings & Host-Port Exposure (`Decision 1: Option A` + Security Rows 3, 4, 10b):** [`infrastructure/bootstrap/main.tf`](../../infrastructure/bootstrap/main.tf) omits `controllerManager`, `scheduler`, and `etcd` metrics bind overrides. Talos `v1.14.6` binds `:10257`, `:10259`, and `:2381` strictly to `127.0.0.1` (`connection refused` on scrapes). Phase 1 inspects static-pod liveness probe hosts first (`0.0.0.0` if probes target `127.0.0.1`, else `10.10.10.51`), binds `etcd` `listen-metrics-urls` to `http://127.0.0.1:2381,http://10.10.10.51:2381`, and pairs them with **Talos `NetworkRuleConfig` host-firewall rules across both `controlplane` (`2381`, `10257`, `10259`, `9100`, `9962–9965`) and `workers` (`9100`, `9962, 9964, 9965`)** restricting ingress strictly to cluster node IPs (`10.10.10.51/32`, `.52/32`, `.53/32`) and pod CIDR (`10.244.0.0/16`).
   * **Talos Private Root Mount Propagation (`node-exporter` Crash Loop):** Talos mounts `/` (`squashfs`) as `private` rather than `shared`/`slave`. Upstream `prometheus-node-exporter` defaults `hostRootFsMount.mountPropagation: HostToContainer`, which `containerd` rejects (`is not a shared or slave mount`). Must explicitly set `prometheus-node-exporter.hostRootFsMount.mountPropagation: None` alongside `kubeRBACProxy.enabled: true` (**Row 10b**).
   * **Least-Privilege Two-Namespace PSA Split (`Security Row 5`):** Rather than granting `enforce: privileged` to the entire observability stack, host-mounting DaemonSets (`prometheus-node-exporter` via `namespaceOverride: "monitoring-agents"` and `Grafana Alloy`) are isolated inside **`Namespace/monitoring-agents` (`pod-security.kubernetes.io/enforce: privileged`)**, while **`Namespace/monitoring` enforces `pod-security.kubernetes.io/enforce: restricted`** across `prometheus`, `alertmanager`, `grafana` (with `initChownData.enabled: false` and hardened sidecars), `operator`, `kube-state-metrics`, `loki`, `tempo`, and `mimir`.
4. **40 GB RAM (`worker-2` = 8 GB), Rotational SATA HDD & Hubble Cardinality Guardrails (`Security Row 9`):**
   * Microservices topologies (`mimir-distributed` 4–8 GiB idle RAM, `loki` Memcached `chunksCache`/`resultsCache` 4–6 GiB RAM, `tempo-distributed`) would immediately trigger `Insufficient memory` / `OOMKilled` failures on `worker-2` (`8 GB`) and `worker-1` (`12 GB`) and saturate rotational SATA HDD spindles via double WAL writes over 2-replica Longhorn iSCSI.
   * All three storage backends (`Loki`, `Tempo`, `Mimir`) run in **Single-Binary / Monolithic mode (`replicas: 1`)** (`chunksCache.enabled: false`, `resultsCache.enabled: false`, `gateway.enabled: false`), every `kube-prometheus-stack` pod declares explicit CPU/memory requests & limits plus `enforcedSampleLimit`/`enforcedLabelLimit`, Hubble DNS metrics apply `metricRelabelings` to drop unbounded FQDN query-name labels, and compressed long-term blocks offload to **SeaweedFS S3** (`lgtm-loki`, `lgtm-tempo`, `lgtm-mimir` with `s3ForcePathStyle: true` and `region: homelab-local`).
5. **Plane 1 DR Chicken-and-Egg Trap on `ServiceMonitor` CRDs & CRD Cascade-Delete Protection (Core Invariant #2):**
   * Enabling `serviceMonitor.enabled: true` inside Plane 1 OpenTofu (`helm_release.cilium` or `helm_release.argocd` in [`infrastructure/bootstrap/main.tf`](../../infrastructure/bootstrap/main.tf)) would break clean bare-metal DR `tofu apply` because `monitoring.coreos.com/v1` CRDs do not exist until ArgoCD boots. Plane 1 OpenTofu exposes **metrics ports/Services only** (`serviceMonitor.enabled: false`), while all `ServiceMonitor` CRs deploy in Plane 2 Sync Wave `3` (`infrastructure/observability/monitors/`).
   * `prometheus-operator-crds` deploys in an isolated Sync Wave `-1` ArgoCD `Application` omitting `resources-finalizer.argocd.argoproj.io`, setting `automated.prune: false`, and injecting `argocd.argoproj.io/sync-options: Prune=false,Delete=false` on every CRD (**Decision 4: Option A** / Core Invariant #2).
6. **Least-Privilege Collector/UI RBAC & Scrape SSRF Hardening (`Security Rows 1, 2, 6, 7, 10a`):**
   * Upstream `Grafana`, `Alloy`, and `kube-state-metrics` charts default to `ClusterRole` grants reading **`secrets` cluster-wide** (exposing `external-secrets/gitlab-secret-token`). Manifests must enforce `grafana.rbac.namespaced: true` (`sidecar.*.resource: configmap`, `searchNamespace: "monitoring"`), strip `secrets`/`configmaps` from `Alloy` `rbac` and `kube-state-metrics.collectors`, drop `gitlab-runner` CI build-pod stdout logs in `Alloy` `discovery.relabel`, disable Prometheus `enableAdminAPI: false`, and enforce `arbitraryFSAccessThroughSMs.deny: true` (or an explicit platform-namespace `serviceMonitorNamespaceSelector` allowlist including `monitoring` and `monitoring-agents` if built-in control-plane/`kubeRBACProxy` monitors require `bearerTokenFile`).
7. **Zero-Token-in-Git, Grafana Session Hardening & Bucket-Scoped S3 IAM (`ADR-0013` Parity + `Security Row 12`):**
   * All runtime secrets hydrate exclusively from **5** Masked GitLab CI/CD Variables via ESO `v1` `ExternalSecret`:
     * `Secret/grafana-admin-credentials` (`GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`, `GRAFANA_SECRET_KEY`) bound via `grafana.admin.existingSecret` + `GF_SECURITY_SECRET_KEY` (`cookie_secure: true`, `cookie_samesite: lax`, `disable_gravatar: true`, `editable: false` datasources).
     * Dedicated `lgtm-observability` identity added to [`infrastructure/storage/seaweedfs/s3-external-secret.yaml`](../../infrastructure/storage/seaweedfs/s3-external-secret.yaml) (`S3_LGTM_ACCESS_KEY`, `S3_LGTM_SECRET_KEY`), restricted **strictly** to `lgtm-loki`, `lgtm-tempo`, and `lgtm-mimir` (zero access to `velero-backups` or `argo-artifacts`), hydrated into `monitoring/lgtm-s3-credentials` (`S3_ACCESS_KEY`, `S3_SECRET_KEY`) and expanded at runtime via `-config.expand-env=true`.

### Cross-Layer Datapath & Telemetry Control-Flow Summary

```mermaid
flowchart TD
    subgraph Cloud["Cloud Edge & GitLab Source of Truth"]
        CDNS["Google Cloud DNS (lab.nkester.com)<br/>*.lab.nkester.com -> 10.10.10.18"]
        GL["GitLab Project 32259774 CI/CD Variables<br/>GRAFANA_ADMIN_* + GRAFANA_SECRET_KEY + S3_LGTM_*"]
    end

    subgraph GWLayer["North-South Gateway Plane (namespace: gateway-system)"]
        GW["Cilium Gateway API (VIP: 10.10.10.18:443)<br/>Wildcard TLS 1.3 + from: Same"]
        HR["HTTPRoute/grafana (grafana.lab.nkester.com)<br/>Referrer-Policy: no-referrer + Forecastle Card"]
    end

    subgraph Targets["Cluster Scrape & Log/Trace Sources (Talos Host Firewall Protected)"]
        CP["Talos Control Plane (.51, NetworkRuleConfig)<br/>apiserver:6443 | controller:10257 | scheduler:10259 | etcd:2381"]
        Plat["Platform Services (Cilium/Envoy/Hubble, ArgoCD,<br/>Longhorn, SeaweedFS, cert-manager, ESO, Workflows, Knative)"]
        Pods["Node /var/log/pods (excluding CI build pods)<br/>+ OTLP Trace Producers (:4317/:4318)"]
    end

    subgraph Agents["Node Collector Plane (namespace: monitoring-agents | PSA: privileged)"]
        NE["prometheus-node-exporter DaemonSet<br/>(kube-rbac-proxy :9100 HTTPS + mountPropagation: None)"]
        Alloy["Grafana Alloy DaemonSet (3 Nodes, hostNetwork: false)<br/>Minimal RBAC (No Secrets) + OTLP Receiver (:4317/:4318)"]
    end

    subgraph Mon["Observability Core Plane (namespace: monitoring | PSA: restricted)"]
        ESO["ESO ExternalSecrets (Wave 1)<br/>grafana-admin-credentials + lgtm-s3-credentials"]
        Graf["Grafana OSS (:80 -> :3000, Namespaced RBAC, ConfigMap-Only)<br/>ReferenceGrant: allow-gateway-to-grafana"]
        Prom["Prometheus (:9090, 48h Hot TSDB, 10Gi PVC)<br/>+ Alertmanager (:9093, 2Gi PVC) + KSM (No Secrets)"]
        Mimir["Mimir Monolithic (-target=all, Digest-Pinned, :8080, 5Gi PVC)<br/>Long-Term PromQL Block Engine"]
        Loki["Loki SingleBinary (:3100, TSDB v13, 5Gi WAL PVC)"]
        Tempo["Tempo SingleBinary (:3200 / OTLP :4317, 5Gi WAL PVC)"]
    end

    subgraph S3Layer["FOSS Object Storage Plane (namespace: seaweedfs)"]
        S3["SeaweedFS S3 (:8333, region: homelab-local)<br/>Buckets: lgtm-mimir | lgtm-loki | lgtm-tempo<br/>(Haystack '000' over Longhorn 2x Replicas)"]
    end

    Client["Workstation / Mobile Browser"] -->|"DNS A: 10.10.10.18"| CDNS
    Client -->|"HTTPS TLS 1.3"| GW --> HR -->|"ReferenceGrant"| Graf
    GL -->|"ClusterSecretStore"| ESO -.-> Graf & Loki & Tempo & Mimir
    Prom -->|"Scrape ServiceMonitors"| CP & Plat & NE
    Prom -->|"remoteWrite (WireGuard E-W)"| Mimir
    Pods --> Alloy
    Alloy -->|"loki.write (WireGuard E-W)"| Loki
    Alloy -->|"OTLP Batch (WireGuard E-W)"| Tempo
    Mimir & Loki & Tempo -->|"Path-Style SigV4 S3 (WireGuard E-W)"| S3
    Graf -->|"Unified Query & Correlation"| Prom & Mimir & Loki & Tempo
```

---

## 2. Pre-Flight Audit & Proactive Vendor / Supply-Chain Risk Disclosure (Core Invariant #11)

### 2.1 Hardware, Tooling & Token Pre-Flight Baseline
* **Cluster Footprint Verified (`docs/hardware_inventory.csv` & `terraform.tfvars`):**
  * `controlplane-1` (`10.10.10.51`): `i7-3770`, `20 GB` DDR3, `256 GB` SSD (OS/`etcd` isolated) + `1.0 TB` SATA HDD (`/var/mnt/longhorn-extra`), `Talos v1.14.6` / `K8s v1.36.1`.
  * `worker-1` (`10.10.10.52`): `i5-8400`, `12 GB` DDR4 (`11 GiB` usable), Dual `1.0 TB` SATA HDDs, `Talos v1.14.6` / `K8s v1.36.1`.
  * `worker-2` (`10.10.10.53`): `ideacenter 310S`, **`8 GB` DDR3L**, `465.8 GB` SATA HDD, `Talos v1.14.6` / `K8s v1.36.1`.
* **LGTM Resource Budget Allocation (`Security Row 9`):** Explicit steady-state requests capped at **`~1.95 GiB` RAM** (hard limits **`~5.25 GiB`** across all pods/DaemonSets) and **`27 Gi` logical (`54 Gi` Longhorn 2x-replicated)** local WAL/hot-TSDB PVCs (`Prometheus 10Gi`, `Mimir 5Gi`, `Loki 5Gi`, `Tempo 5Gi`, `Alertmanager 2Gi`), preserving ample headroom on `8 GB` `worker-2` for Epic 6 (`CloudNativePG`, `RStudio`, `VSCode`, `KubeFlow`).
* **Local CLI Verification:** Verified `talosctl` (`/usr/local/bin/talosctl`), `kubectl` (`/usr/bin/kubectl`), and `helm` (`/usr/sbin/helm`); `tofu` path availability in the operator's interactive shell is verified in Phase 1 prior to Plane 1 `tofu plan`.
* **GitLab Token & Masked Variable Pre-Flight (`Security Row 12`):** Requires active `read_api` GitLab PAT in `ClusterSecretStore/gitlab-secret-store` plus **5** new Masked GitLab CI/CD Variables (`GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`, `GRAFANA_SECRET_KEY`, `S3_LGTM_ACCESS_KEY`, `S3_LGTM_SECRET_KEY`) created out-of-band during Phase 2.

### 2.2 Upstream Component Matrix & Proactive Vendor / Supply-Chain Risk Disclosure

| Component | Source Repository / Registry | Target Series (Pinned in Phase 1) | FOSS License | Supply-Chain / Vendor Risk & Sync Contract (Core Invariant #11) |
| :--- | :--- | :--- | :--- | :--- |
| **`prometheus-operator-crds`** | `https://prometheus-community.github.io/helm-charts` | `25.x`–`34.x` *(matched to `kube-prometheus-stack`)* | `Apache-2.0` | **Risk:** Controller-vs-CRD schema drift if `kube-prometheus-stack` upgrades without bumping `prometheus-operator-crds`. **Sync Contract:** Owner = `Builder`; pin exact chart version in `argocd/apps/prometheus-operator-crds.yaml` (`prune: false`, `Prune=false,Delete=false`); refresh lockstep whenever `kube-prometheus-stack` bumps. |
| **`kube-prometheus-stack`** (`Prometheus`, `Alertmanager`, `Operator`, `KSM`, `Node-Exporter`, `Grafana`) | `https://prometheus-community.github.io/helm-charts` (`quay.io/prometheus/*`, `registry.k8s.io/kube-state-metrics/*`, `docker.io/grafana/grafana`) | `83.x`–`88.x`+ *(K8s `1.36` verified)* | `Apache-2.0` (Prom/AM/KSM/NE) & `AGPL-3.0` (Grafana OSS) | **Risk:** Subchart `grafana` could switch image defaults, grant cluster-wide `secrets` RBAC, or enable phone-home analytics; Docker Hub anonymous pull rate-limiting (`100 pulls/6h` per WAN IP). **Sync Contract:** Explicitly pin OSS `grafana/grafana` (never `grafana-enterprise`), enforce `rbac.namespaced: true` + `configmap`-only sidecars, disable outbound update/reporting/Gravatar checks, and stagger rolling updates. |
| **`Grafana Loki`** (`SingleBinary`) | `https://grafana-community.github.io/helm-charts` (`docker.io/grafana/loki`) | Chart `22.x` (`Loki 3.x`) | `AGPL-3.0` | **Risk:** Corporate `grafana/helm-charts` migrated OSS Loki to `grafana-community/helm-charts` (retaining GEL focus in legacy repo); AGPLv3 network copyleft if binary is modified; TSDB schema breaking changes across major versions (`v13`). **Sync Contract:** Track `grafana-community/loki` exclusively, run unmodified OSS image, disable `analytics.reporting_enabled`, and lock `schema: v13` with explicit `from` date. |
| **`Grafana Tempo`** (`SingleBinary`) | `https://grafana-community.github.io/helm-charts` (`docker.io/grafana/tempo`) | Chart `3.x` (`Tempo 2.x`) | `AGPL-3.0` | **Risk:** Chart migrated to `grafana-community/helm-charts`; outbound usage reporting enabled by default in some versions. **Sync Contract:** Track `grafana-community/tempo`, run unmodified OSS `grafana/tempo`, and set `reportingEnabled: false`. |
| **`Grafana Mimir`** (`Monolithic -target=all`) | Declarative Kustomize `StatefulSet` (`docker.io/grafana/mimir`) | `v3.2.x@sha256:<digest>` *(verified in Phase 1 — `Row 13`)* | `AGPL-3.0` | **Risk:** Upstream only publishes a microservices Helm chart (`mimir-distributed`, 4–8 GiB idle RAM) with no official monolithic Helm chart; mutable Docker Hub tags; major `v3.x` config flag deprecations. **Sync Contract:** Pin immutable `grafana/mimir:<tag>@sha256:<digest>` in `infrastructure/observability/mimir/`, set `usage_stats.enabled: false`, and audit release notes + refresh SHA-256 digest on version bumps. |
| **`Grafana Alloy`** (`DaemonSet`) | `https://grafana.github.io/helm-charts` (`docker.io/grafana/alloy`) | Chart `1.17.x` (`Alloy v1.23.x`) | `Apache-2.0` | **Risk:** Replaces **EOL `Promtail`** (EOL March 2, 2026); default chart RBAC grants cluster-wide `secrets` read; experimental River blocks can change syntax. **Sync Contract:** Track `grafana/alloy`, override RBAC to strip `secrets`/`configmaps`, lock `stability.level: generally-available`, and pass `--disable-reporting`. |

> **AGPLv3 Compliance Note (`Grafana`, `Loki`, `Tempo`, `Mimir`):** GNU AGPLv3 is an OSI-approved Free and Open Source Software license (compliant with Core Invariant #1, identical in license family to `Garage` evaluated in [ADR-0011](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md)). AGPLv3 Section 13 source-distribution requirements trigger *only* when conveying or serving a **modified** version of the AGPLv3 program over a network; deploying unmodified upstream OSS images inside our private RFC 1918 enclave (`https://grafana.lab.nkester.com`) imposes zero copyleft obligations on repository manifests or Epic 6 ORSA workloads.

---

## 3. Architectural Trade-Off Decisions (Locked 2026-12-27 — Option A / A / A / A)

> [!NOTE]
> All four decisions were locked by the user via inline plan comments on 2026-12-27 (**Decision 1: A**, **Decision 2: A**, **Decision 3: A**, **Decision 4: A**), and all approved Section 5 pre-execution security screening controls have been integrated directly into Phases 1–8. Rejected options are retained below for ADR-0015 lineage.

### Decision 1: Talos Control-Plane (`controller-manager`, `scheduler`, `etcd`) & Cilium Metrics Exposure (DoD #1) — **Option A Locked (Hardened via Rows 3, 4 & 10b)**
* **Selected — Option A: Declarative Plane 1 OpenTofu Metrics Exposure + Talos `NetworkRuleConfig` Host Firewall (`infrastructure/bootstrap/main.tf`)**
  * Verifies control-plane static-pod liveness probe host in Phase 1 (`0.0.0.0` if probes target `localhost`, else `10.10.10.51`), binds `etcd.extraArgs.listen-metrics-urls: "http://127.0.0.1:2381,http://10.10.10.51:2381"`, enables Cilium Agent (`:9962`), Operator (`:9963`), and Envoy Gateway (`:9964`) Prometheus ports (`serviceMonitor.enabled: false`), enables `metrics.enabled: true` on `helm_release.argocd` (`serviceMonitor.enabled: false`), and declares **Talos `NetworkRuleConfig` host-firewall rules across `controlplane-1` (`2381`, `10257`, `10259`, `9100`, `9962–9965`) and `worker-1`/`worker-2` (`9100`, `9962, 9964, 9965`)** dropping non-cluster VLAN 1/LAN ingress to host metrics ports immediately.
* *(Rejected: Option B — Plane 2 only; disabling `kubeControllerManager`, `kubeScheduler`, and `kubeEtcd` scrapers).*

### Decision 2: Long-Term Metrics Engine & `Mimir` Topology on 40 GB / Rotational-HDD Hardware — **Option A Locked (Hardened via Rows 9 & 13)**
* **Selected — Option A: True 4-Pillar LGTM (`Prometheus` 48h Hot TSDB → `remoteWrite` → Digest-Pinned Monolithic `Mimir` `-target=all` + `SeaweedFS S3`)**
  * Runs `Prometheus` (`retention: 48h`, `retentionSize: 8GB` on `10Gi` Longhorn PVC) for fast local scraping and S3-independent Alertmanager evaluation, streaming samples via bounded `remoteWrite` to a 1-replica `restricted`-PSA `StatefulSet` running digest-pinned OSS `grafana/mimir:<tag>@sha256:<digest>` (`-target=all`, `multitenancy_enabled: false`, `5Gi` Longhorn WAL PVC, `512Mi` request / `1.5Gi` limit) flushing compressed TSDB blocks to SeaweedFS S3 (`bucket: lgtm-mimir`, `region: homelab-local`).
* *(Rejected: Option B — Prometheus-only local 15d Longhorn PVC deferring `Mimir`; also rejected `mimir-distributed` microservices chart due to 4–8 GiB idle RAM starvation).*

### Decision 3: Node Log & Distributed Trace Collection Agent (`Promtail` EOL Replacement) — **Option A Locked (Hardened via Rows 2, 5 & 10a)**
* **Selected — Option A: Unified `Grafana Alloy` (`Apache-2.0`) DaemonSet in `monitoring-agents` (Pod Logs → `Loki` + In-Cluster OTLP `4317`/`4318` → `Tempo`)**
  * Deploys official `grafana/alloy` native ArgoCD Helm chart as a 3-node `DaemonSet` (`hostNetwork: false`, minimal RBAC with zero `secrets`/`configmaps` permissions, dropping `gitlab-runner` CI build-pod logs) inside isolated `Namespace/monitoring-agents` (`enforce: privileged`), tailing `/var/log/pods` read-only into `Loki` and exposing `alloy.monitoring-agents.svc.cluster.local:4317`/`4318` for batched OTLP trace forwarding to `Tempo`.
* *(Rejected: Option B — `Fluent Bit` DaemonSet for logs + direct workload-to-Tempo OTLP).*

### Decision 4: `prometheus-operator-crds` (`monitoring.coreos.com/v1`) Lifecycle Governance — **Option A Locked**
* **Selected — Option A: Dedicated Sync Wave `-1` Native ArgoCD Helm `prometheus-operator-crds` App (`prune: false`, No Finalizer, `Prune=false,Delete=false`)**
  * Deploys `prometheus-community/prometheus-operator-crds` via native ArgoCD Helm at Sync Wave `-1` (`ServerSideApply=true`, `ServerSideDiff=true`, `automated.prune: false`, omitting `resources-finalizer.argocd.argoproj.io`, and setting `crds.annotations: {"argocd.argoproj.io/sync-options": "Prune=false,Delete=false"}`), while `kube-prometheus-stack` (Sync Wave `2`) sets `crds.enabled: false`.
* *(Rejected: Option B — Vendoring ~50,000 lines of raw `monitoring.coreos.com/v1` CRD YAML in Git).*

---

## 4. Phased Action Plan (Mapped to DoD #1, DoD #2 & Epic 5 DoD #1)

> [!NOTE]
> All approved Section 5 security screening remediations (**Rows 1–10, 12–13**), user dispositions (**Row 11** deferred to Feature 5.2; **Row 14** Phase 5 `kubectl exec` check retained), and Gemini Carbon cross-model Auditor refinements are integrated directly into Phases 1–8 below.

### Phase 1: Read-Only Pre-Flight Telemetry, Probe/RBAC Dry-Runs & Upstream Digest Audit
* **Maps to DoD #1, DoD #2 & Security Rows 1, 2, 3, 7, 13 (Prerequisite):** Establish live node memory/CPU headroom, Longhorn per-disk capacity, control-plane static-pod probe hosts, rendered chart RBAC/`ServiceMonitor` token mechanics, and exact upstream chart versions + Mimir SHA-256 image digest prior to authoring HCL or YAML.
* **Proposed Changes:** None (strictly read-only inspection).
* **Validation Block (Phase 1):**

Verify local workstation CLI binaries (`tofu`, `talosctl`, `kubectl`, `helm`):
```bash
which tofu talosctl kubectl helm
```

Inspect live Kubernetes node status and Talos/Kubernetes versions:
```bash
kubectl get nodes -o wide
```

Inspect `kube-controller-manager` and `kube-scheduler` static-pod `livenessProbe` / `startupProbe` host bindings on `controlplane-1` (**Row 3** — confirms whether probes target `127.0.0.1`/`localhost`, requiring `bind-address: 0.0.0.0` + `NetworkRuleConfig`, or allow `10.10.10.51`):
```bash
kubectl get pods -n kube-system -l 'tier=control-plane' -o custom-columns=NAME:.metadata.name,LIVENESS_HOST:.spec.containers[0].livenessProbe.httpGet.host,LIVENESS_PORT:.spec.containers[0].livenessProbe.httpGet.port,STARTUP_HOST:.spec.containers[0].startupProbe.httpGet.host
```

Inspect live CPU and memory requests/allocatable headroom across `controlplane-1`, `worker-1` (`12 GB`), and `worker-2` (`8 GB`):
```bash
kubectl describe nodes | grep -A 6 "Allocated resources:"
```

Inspect Longhorn per-disk maximum vs. available storage bytes and active volume health:
```bash
kubectl get nodes.longhorn.io -n longhorn-system -o go-template='{{range .items}}{{.metadata.name}}{{"\n"}}{{range $k, $v := .status.diskStatus}}  {{$k}} -> max={{$v.storageMaximum}} avail={{$v.storageAvailable}} {{range $v.conditions}}{{.type}}={{.status}} {{end}}{{"\n"}}{{end}}{{end}}'
```

```bash
kubectl get volumes.longhorn.io -n longhorn-system -o custom-columns=NAME:.metadata.name,SIZE:.spec.size,STATE:.status.state,ROBUSTNESS:.status.robustness
```

Verify baseline ArgoCD application sync/health status across all existing waves:
```bash
kubectl get applications -n argocd
```

Register and update upstream observability Helm repositories locally to extract exact latest stable chart and `APP VERSION` pins:
```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
```

```bash
helm repo add grafana-community https://grafana-community.github.io/helm-charts
```

```bash
helm repo add grafana https://grafana.github.io/helm-charts
```

```bash
helm repo update
```

```bash
helm search repo prometheus-community/prometheus-operator-crds --max-col-width 80
```

```bash
helm search repo prometheus-community/kube-prometheus-stack --max-col-width 80
```

```bash
helm search repo grafana-community/loki --max-col-width 80
```

```bash
helm search repo grafana-community/tempo --max-col-width 80
```

```bash
helm search repo grafana/alloy --max-col-width 80
```

Dry-run `helm template` in Phase 1 during `Builder` schema verification to confirm: (a) zero `secrets` grants on `Grafana` (`rbac.namespaced: true`, `sidecar.*.resource: configmap` — **Row 1**) and `Alloy` (`rbac` override — **Row 2**); (b) whether built-in control-plane and `kubeRBACProxy` `ServiceMonitor`s reference `bearerTokenFile` under `arbitraryFSAccessThroughSMs.deny: true` (**Row 7 & Row 10b**); and (c) resolve the immutable `linux/amd64` `sha256` digest for `docker.io/grafana/mimir:3.2.x` (**Row 13**).

---

### Phase 2: Plane 1 Metrics & Host-Firewall Hardening (`Decision 1: Option A`), S3 IAM, CRD Guardrails & Dual-Namespace ESO Secrets
* **Maps to DoD #1 (`Prometheus scraping all targets`) & Security Rows 3, 4, 5, 10b, 12:** Exposes control-plane/CNI metrics endpoints behind Talos `NetworkRuleConfig` host-firewall allowlists across all 3 nodes (gated by an off-repo `etcd` snapshot), provisions isolated S3 buckets + least-privilege IAM, installs protected `monitoring.coreos.com/v1` CRDs at Sync Wave `-1`, and creates split `restricted`/`privileged` observability namespaces + ESO secrets at Sync Wave `1`.
* **Out-of-Band Pre-Requisite (Single-Step Gated During Execution):** User creates **5** Masked GitLab CI/CD Variables in Project `32259774`: `GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`, `GRAFANA_SECRET_KEY` (**Row 12**), `S3_LGTM_ACCESS_KEY`, and `S3_LGTM_SECRET_KEY`.
* **Proposed Changes:**
  * **`infrastructure/bootstrap/main.tf` [MODIFY]** (`STATE_NAME="homelab-bootstrap"`, `Decision 1: Option A` + `Rows 3, 4, 10b`)
    * **What it does:**
      1. Sets `controllerManager.extraArgs.bind-address` and `scheduler.extraArgs.bind-address` per Phase 1 static-pod probe verification (`0.0.0.0` if probes target `127.0.0.1`, otherwise `var.control_plane.ip` `10.10.10.51`) and sets `etcd.extraArgs.listen-metrics-urls = "http://127.0.0.1:2381,http://${var.control_plane.ip}:2381"` in `data.talos_machine_configuration.controlplane`.
      2. Appends declarative Talos `NetworkRuleConfig` host-firewall patches restricting TCP metrics ingress strictly to cluster node IPs (`10.10.10.51/32`, `10.10.10.52/32`, `10.10.10.53/32`) and pod CIDR (`10.244.0.0/16`) on **`controlplane-1`** (`ports: [2381, 10257, 10259, 9100, 9962, 9963, 9964, 9965]`) **and on `worker-1` / `worker-2`** (`ports: [9100, 9962, 9964, 9965]`), leaving North-South Gateway VIP ports (`80`/`443`), Kubernetes API (`6443`), Talos API (`50000`), WireGuard (`51871/udp`), and Longhorn (`9500+`) untouched.
      3. Enables `prometheus.enabled: true`, `operator.prometheus.enabled: true`, and `envoy.prometheus.enabled: true` (keeping `serviceMonitor.enabled: false`) in `helm_release.cilium`, and enables `controller.metrics.enabled: true`, `server.metrics.enabled: true`, `repoServer.metrics.enabled: true`, and `applicationSet.metrics.enabled: true` (keeping `serviceMonitor.enabled: false`) in `helm_release.argocd`.
    * **Why it is needed:** Unblocks **DoD #1** across control-plane, CNI, and GitOps daemons without Plane 1 DR CRD deadlocks while immediately blocking non-cluster VLAN 1 / LAN hosts from scraping unauthenticated host-networked `:2381`, `:9100`, or `:9962–9965` endpoints.
  * **`infrastructure/storage/seaweedfs/s3-external-secret.yaml` [MODIFY] & `argocd/apps/seaweedfs.yaml` [MODIFY]**
    * **What it does:** Adds a dedicated `lgtm-observability` IAM identity in `seaweedfs_s3_config` hydrated from `S3_LGTM_ACCESS_KEY` / `S3_LGTM_SECRET_KEY` with permissions restricted strictly to `lgtm-loki`, `lgtm-tempo`, and `lgtm-mimir` (`Read`, `Write`, `List`, `Tagging`), and adds `lgtm-loki`, `lgtm-tempo`, and `lgtm-mimir` (`anonymousRead: false`) to `s3.createBuckets` in `argocd/apps/seaweedfs.yaml`.
    * **Why it is needed:** Enforces least-privilege bucket isolation ([ADR-0013](../adr/0013-seaweedfs-s3-architecture.md)) so observability pods never hold `admin` keys or access `velero-backups` / `argo-artifacts`.
  * **`argocd/apps/prometheus-operator-crds.yaml` [NEW]** (`sync-wave: "-1"`, `Decision 4: Option A`)
    * **What it does:** Deploys `prometheus-community/prometheus-operator-crds` via native ArgoCD Helm with `ServerSideApply=true`, `ServerSideDiff=true`, `automated.prune: false`, **no** `resources-finalizer.argocd.argoproj.io`, and `crds.annotations: {"argocd.argoproj.io/sync-options": "Prune=false,Delete=false"}`.
    * **Why it is needed:** Establishes `ServiceMonitor`, `PodMonitor`, `PrometheusRule`, and `ScrapeConfig` CRDs ahead of all Sync Wave `0–3` applications while enforcing Core Invariant #2's cascade-delete blast-radius guardrails.
  * **`argocd/apps/observability-config.yaml` [NEW] & `infrastructure/observability/config/` (`namespaces.yaml`, `grafana-admin-external-secret.yaml`, `lgtm-s3-external-secret.yaml`, `kustomization.yaml`) [NEW]** (`sync-wave: "1"`, `Rows 5 & 12`)
    * **What it does:**
      1. Declares **`Namespace/monitoring`** with `pod-security.kubernetes.io/enforce: restricted` (`audit: restricted`, `warn: restricted`) for all core observability servers (`Prometheus`, `Alertmanager`, `Grafana`, `Operator`, `KSM`, `Mimir`, `Loki`, `Tempo`).
      2. Declares **`Namespace/monitoring-agents`** with `pod-security.kubernetes.io/enforce: privileged` (`audit: privileged`, `warn: privileged`) strictly for host-mounting node DaemonSets (`prometheus-node-exporter` and `Grafana Alloy`).
      3. Hydrates `Secret/grafana-admin-credentials` (`admin-user`, `admin-password`, `secret-key`) and `Secret/lgtm-s3-credentials` (`S3_ACCESS_KEY`, `S3_SECRET_KEY`) in `namespace: monitoring` via ESO `external-secrets.io/v1`.
    * **Why it is needed:** Prevents privilege escalation across core LGTM servers via Kubernetes `restricted` PSA admission (**Row 5**) and guarantees ESO-managed secrets exist before Sync Wave `2` workloads start (`Zero-Token-in-Git`).
* **Validation Block (Phase 2):**

Verify Plane 1 OpenTofu `tofu plan` modifies **only** `machine_configuration` and Helm values with **zero** `image` replacements and `0 to destroy` (**Row 4a** — executed after `./init-state.sh`):
```bash
tofu -chdir=infrastructure/bootstrap plan
```

Capture a read-only point-in-time `etcd` snapshot **outside the Git repository working tree** (`chmod 600`) immediately prior to `tofu apply` (**Row 4b** — protects single-node control plane prior to Feature 5.3 Velero without risking `git add` secret leakage):
```bash
mkdir -p ~/homelab-backups
```

```bash
talosctl --nodes 10.10.10.51 etcd snapshot ~/homelab-backups/etcd-pre-5-1.snapshot
```

```bash
chmod 600 ~/homelab-backups/etcd-pre-5-1.snapshot
```

Verify Talos cluster health, Kubernetes `/readyz`, and compiled kernel `nftables` ingress rules across all 3 nodes post-`tofu apply` (**Rows 3, 4c & 10b**):
```bash
talosctl health --nodes 10.10.10.51
```

```bash
kubectl get --raw /readyz
```

```bash
talosctl get nftableschains --nodes 10.10.10.51,10.10.10.52,10.10.10.53
```

Execute an **expected-failure** probe from the workstation (if outside `10.10.10.51–.53`) against `http://10.10.10.51:2381/metrics` and `http://10.10.10.51:9965/metrics` confirming `NetworkRuleConfig` drops non-cluster scrapes (**Row 3**):
```bash
curl -m 3 -v http://10.10.10.51:2381/metrics
```

Verify Prometheus Operator CRDs carry `Prune=false,Delete=false`, split PSA labels exist on `monitoring` (`restricted`) and `monitoring-agents` (`privileged`), and all `ExternalSecret`s report `SecretSynced`:
```bash
kubectl get crd servicemonitors.monitoring.coreos.com podmonitors.monitoring.coreos.com prometheusrules.monitoring.coreos.com -o custom-columns=NAME:.metadata.name,SYNC_OPTIONS:.metadata.annotations.argocd\.argoproj\.io/sync-options
```

```bash
kubectl get ns monitoring monitoring-agents -o custom-columns=NAME:.metadata.name,PSA_ENFORCE:.metadata.labels.pod-security\.kubernetes\.io/enforce
```

```bash
kubectl get externalsecret -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,REASON:.status.conditions[0].reason,READY:.status.conditions[0].status
```

---

### Phase 3: Deploy Digest-Pinned `Mimir` (`Decision 2: Option A`) & Hardened `kube-prometheus-stack` (`Prometheus`, `Alertmanager`, `Grafana`)
* **Maps to DoD #1, DoD #2 & Security Rows 1, 5, 6, 7, 9, 10b, 12, 13:** Activates core cluster scraping, Alertmanager, digest-pinned long-term Mimir S3 offload, and hardened Grafana OSS under `enforce: restricted` PSA with namespaced `ConfigMap`-only RBAC.
* **Proposed Changes:**
  * **`argocd/apps/mimir.yaml` [NEW] & `infrastructure/observability/mimir/` (`statefulset.yaml`, `configmap.yaml`, `service.yaml`, `kustomization.yaml`) [NEW]** (`sync-wave: "2"`, `Decision 2: Option A` + `Rows 5 & 13`)
    * **What it does:** Deploys a 1-replica `StatefulSet` in `namespace: monitoring` (`enforce: restricted`) running **digest-pinned** OSS `grafana/mimir:<tag>@sha256:<digest>` (`-target=all`, `-config.expand-env=true`, `multitenancy_enabled: false`, `usage_stats.enabled: false`) with `automountServiceAccountToken: false`, explicit `restricted`-compliant `securityContext` (`runAsNonRoot: true`, `runAsUser: 10001`, `fsGroup: 10001`, `fsGroupChangePolicy: "OnRootMismatch"`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`), `5Gi` Longhorn RWO WAL/compactor PVC, bounded resources (`100m / 512Mi` requests, `1536Mi` limit), and path-style SeaweedFS S3 block storage (`seaweedfs-s3.seaweedfs.svc.cluster.local:8333`, `bucket_name: lgtm-mimir`, `region: homelab-local`, credentials from `Secret/lgtm-s3-credentials`).
    * **Why it is needed:** Provides horizontally queryable S3-backed long-term PromQL retention (`30d`+) for the **"M"** pillar with immutable image provenance and tight memory bounds.
  * **`argocd/apps/kube-prometheus-stack.yaml` [NEW]** (`sync-wave: "2"`, `Rows 1, 5, 6, 7, 9, 10b, 12`)
    * **What it does:** Deploys official `prometheus-community/kube-prometheus-stack` via native ArgoCD Helm (`crds.enabled: false`, `CreateNamespace=false` using pre-labeled `Namespace/monitoring`, `ServerSideApply=true`, `ServerSideDiff=true`) with:
      1. **Talos Target Alignment & Agent Namespace Isolation (`DoD #1`, `Rows 5 & 10b`):** `kubeProxy.enabled: false`; `kubeEtcd` targeting `["10.10.10.51"]` on HTTP `:2381`; `kubeControllerManager` & `kubeScheduler` targeting `["10.10.10.51"]` over HTTPS (`:10257` / `:10259`); `prometheus-node-exporter` isolated into **`namespaceOverride: "monitoring-agents"`** (`hostRootFsMount.mountPropagation: None`, `kubeRBACProxy.enabled: true`, control-plane tolerations).
      2. **Least-Privilege RBAC & Scrape SSRF Hardening (`Rows 1, 6 & 7`):**
         * `grafana.rbac.namespaced: true`, `grafana.sidecar.dashboards.searchNamespace: "monitoring"`, `grafana.sidecar.datasources.searchNamespace: "monitoring"`, `grafana.sidecar.dashboards.resource: "configmap"`, and `grafana.sidecar.datasources.resource: "configmap"` (**zero cluster-wide or namespaced `secrets` watch/list on Grafana SA**).
         * `kube-state-metrics.collectors` explicitly listed omitting `secrets` and `configmaps`.
         * `prometheusSpec.enableAdminAPI: false`; enables `prometheusSpec.arbitraryFSAccessThroughSMs.deny: true` if Phase 1 `helm template` confirms built-in control-plane/`kubeRBACProxy` `ServiceMonitor`s do not rely on `bearerTokenFile` (otherwise enforces an explicit platform-namespace `serviceMonitorNamespaceSelector`/`podMonitorNamespaceSelector`/`ruleNamespaceSelector` allowlist including `monitoring` and `monitoring-agents`, tracking `deny: true` to Feature 6.2).
      3. **Explicit Resource Limits, Cardinality Caps & S3 Remote-Write (`Row 9`):** Explicit CPU/memory requests and limits on **every** stack component (`prometheus` `200m/768Mi` req, `2Gi` limit; `grafana` `100m/256Mi` req, `512Mi` limit; `prometheusOperator` `50m/128Mi` req, `256Mi` limit; `kube-state-metrics` `50m/128Mi` req, `256Mi` limit; `prometheus-node-exporter` `25m/64Mi` req, `128Mi` limit; `alertmanager` `25m/64Mi` req, `256Mi` limit), `enforcedSampleLimit: 15000`, `enforcedLabelLimit: 64`, local hot TSDB (`retention: 48h`, `retentionSize: 8GB` on `10Gi` Longhorn RWO PVC), bounded `remoteWrite` streaming to `http://mimir.monitoring.svc.cluster.local:8080/api/v1/push`, and `prometheusOperator.admissionWebhooks.certManager.enabled: true`.
      4. **`restricted` PSA Compliance & Grafana Application Hardening (`DoD #2`, `Rows 5 & 12`):** Explicit `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, and `seccompProfile.type: RuntimeDefault` across all primary containers **and sidecars** (`config-reloader`, `grafana-sc-dashboard`/`datasources`, `grafana.initChownData.enabled: false`); `Alertmanager` (`replicas: 1`, `2Gi` Longhorn PVC); pure OSS `grafana/grafana` with `admin.existingSecret: grafana-admin-credentials`, `GF_SECURITY_SECRET_KEY` injected from `Secret/grafana-admin-credentials` (`key: secret-key`), `GF_SERVER_ROOT_URL=https://grafana.lab.nkester.com`, `GF_SECURITY_COOKIE_SECURE=true`, `GF_SECURITY_COOKIE_SAMESITE=lax`, `GF_SECURITY_DISABLE_GRAVATAR=true`, `GF_AUTH_ANONYMOUS_ENABLED=false`, `GF_USERS_ALLOW_SIGN_UP=false`, `GF_ANALYTICS_REPORTING_ENABLED=false`, `GF_ANALYTICS_CHECK_FOR_UPDATES=false`, `GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES=false`, and immutable `editable: false` `additionalDataSources` wiring **`Mimir`**, **`Loki`**, and **`Tempo`** alongside **`Prometheus`** and **`Alertmanager`**.
    * **Why it is needed:** Delivers **DoD #1** and **DoD #2** under Kubernetes `restricted` PSA with zero `secrets` RBAC sprawl, zero hardcoded credentials, and bounded memory usage.
* **Validation Block (Phase 3):**

Verify `mimir` and `kube-prometheus-stack` ArgoCD applications report `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd mimir kube-prometheus-stack
```

Verify core pods/PVCs in `monitoring` (`restricted`) and `prometheus-node-exporter` DaemonSet pods in `monitoring-agents` (`privileged`) report `Running` / `Bound`:
```bash
kubectl get pods,pvc -n monitoring -o wide
```

```bash
kubectl get pods -n monitoring-agents -o wide
```

Verify Grafana ServiceAccount has **zero** `secrets` read permissions (`must return: no` — **Row 1**):
```bash
kubectl auth can-i list secrets -A --as=system:serviceaccount:monitoring:kube-prometheus-stack-grafana
```

```bash
kubectl auth can-i list secrets -n monitoring --as=system:serviceaccount:monitoring:kube-prometheus-stack-grafana
```

---

### Phase 4: Deploy `Loki` & `Tempo` in `monitoring` (`restricted`) + Hardened `Grafana Alloy` in `monitoring-agents` (`Decision 3: Option A`)
* **Maps to Epic 5 DoD #1 (`Metrics, logs, and traces visible in Grafana`) & Security Rows 2, 5, 10a:** Completes the **"L"** and **"T"** pillars under `restricted` PSA in `monitoring` plus 3-node unified log/trace collection in `monitoring-agents` with stripped RBAC and CI secret-log filtering.
* **Proposed Changes:**
  * **`argocd/apps/loki.yaml` [NEW]** (`sync-wave: "2"`, `Row 5`)
    * **What it does:** Deploys `grafana-community/loki` via native ArgoCD Helm into `namespace: monitoring` (`CreateNamespace=false`, `enforce: restricted`) in `SingleBinary` mode (`replicas: 1`, all distributed replicas `0`, `chunksCache.enabled: false`, `resultsCache.enabled: false`, `gateway.enabled: false`, `lokiCanary.enabled: false`, `test.enabled: false`) with `automountServiceAccountToken: false`, TSDB `schema: v13`, `auth_enabled: false`, `analytics.reporting_enabled: false`, `-config.expand-env=true` (`Secret/lgtm-s3-credentials`), path-style SeaweedFS S3 (`seaweedfs-s3.seaweedfs.svc.cluster.local:8333`, bucket `lgtm-loki`, `region: homelab-local`, `s3ForcePathStyle: true`), `5Gi` Longhorn RWO WAL/index PVC, `restricted`-compliant `securityContext` (`runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`), and explicit CPU/memory bounds (`100m / 256Mi` requests, `1Gi` limit).
    * **Why it is needed:** Aggregates and indexes cluster-wide logs into compressed SeaweedFS S3 chunks without Memcached bloat or mounted K8s API tokens.
  * **`argocd/apps/tempo.yaml` [NEW]** (`sync-wave: "2"`, `Row 5`)
    * **What it does:** Deploys `grafana-community/tempo` via native ArgoCD Helm into `namespace: monitoring` (`CreateNamespace=false`, `enforce: restricted`, `replicas: 1`, pure OSS `grafana/tempo`, `automountServiceAccountToken: false`, `reportingEnabled: false`, `-config.expand-env=true` from `Secret/lgtm-s3-credentials`), configuring path-style SeaweedFS S3 trace storage (`seaweedfs-s3.seaweedfs.svc.cluster.local:8333`, bucket `lgtm-tempo`, `forcepathstyle: true`, `insecure: true` over Cilium WireGuard E-W), OTLP receivers (`4317` gRPC, `4318` HTTP), `5Gi` Longhorn RWO WAL PVC, `restricted`-compliant non-root `securityContext`, and bounded resources (`50m / 256Mi` requests, `768Mi` limit).
    * **Why it is needed:** Provides low-overhead distributed trace storage in SeaweedFS S3 correlated directly with Loki logs and Prometheus/Mimir exemplars in Grafana.
  * **`argocd/apps/alloy.yaml` [NEW]** (`sync-wave: "3"`, `Decision 3: Option A` + `Rows 2, 5, 10a`)
    * **What it does:** Deploys official `grafana/alloy` (`Apache-2.0`) via native ArgoCD Helm into **`destination.namespace: monitoring-agents`** (`CreateNamespace=false`, `hostNetwork: false`, tolerating control-plane taints, mounting `/var/log/pods` strictly `readOnly: true`, `stability.level: generally-available`, `--disable-reporting`, bounded resources `50m / 128Mi` requests, `384Mi` limit) with:
      1. **Minimal Least-Privilege RBAC (`Row 2`):** Overrides chart `rbac` rules strictly to read-only `get`/`list`/`watch` on `pods`, `namespaces`, and `nodes` (**zero `secrets` or `configmaps` verbs**).
      2. **CI Secret-Leak Log Drop Filter (`Row 10a`):** Configures `discovery.relabel` `drop` rules excluding `gitlab-runner` spawned CI job pods (`gitlab-runner-job` / build containers) and credential-handling init containers before tailing `/var/log/pods` into `http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push`.
      3. **In-Cluster OTLP Collector Pipeline:** Exposes `ClusterIP` OTLP receivers at `alloy.monitoring-agents.svc.cluster.local:4317` (gRPC) and `:4318` (HTTP), batching spans (`otelcol.processor.batch` → `otelcol.exporter.otlp`) to `tempo.monitoring.svc.cluster.local:4317`.
    * **Why it is needed:** Replaces EOL `Promtail` with an `Apache-2.0` collector while eliminating DaemonSet cluster-wide `Secret` read blast radius and CI stdout secret ingestion.
* **Validation Block (Phase 4):**

Verify `loki`, `tempo`, and `alloy` ArgoCD applications report `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd loki tempo alloy
```

Verify `loki-0` and `tempo-0` in `monitoring` and all 3 `alloy` DaemonSet pods in `monitoring-agents` report `Running` / `Ready`:
```bash
kubectl get pods -n monitoring -l 'app.kubernetes.io/name in (loki,tempo)' -o wide
```

```bash
kubectl get pods -n monitoring-agents -l app.kubernetes.io/name=alloy -o wide
```

Verify Alloy ServiceAccount has **zero** `secrets` read permissions cluster-wide (`must return: no` — **Row 2**):
```bash
kubectl auth can-i list secrets -A --as=system:serviceaccount:monitoring-agents:alloy
```

---

### Phase 5: Platform-Wide `ServiceMonitor` Coverage, Hubble Cardinality Filtering & Declarative Dashboards
* **Maps to DoD #1 (`Prometheus scraping all targets`), DoD #2 (`Grafana dashboards displaying cluster health`) & Security Row 9:** Wires `ServiceMonitor`s across every active platform service with Hubble DNS cardinality relabeling and commits GitOps-managed Grafana dashboards.
* **Proposed Changes:**
  * **Enable Native Chart `ServiceMonitor` Flags Where Supported [MODIFY]:**
    * **What it does:** Enables chart-native `ServiceMonitor` generation on existing Plane 2 native Helm apps where supported (`argocd/apps/longhorn.yaml`, `argocd/apps/cert-manager.yaml`, `argocd/apps/external-secrets-operator.yaml`, `argocd/apps/argo-workflows.yaml`, `argocd/apps/loki.yaml`, `argocd/apps/tempo.yaml`, `argocd/apps/alloy.yaml` — verified against each chart's live `values.yaml` schema in Phase 1).
    * **Why it is needed:** Uses upstream-maintained `ServiceMonitor` templates for Plane 2 operators now that `monitoring.coreos.com/v1` CRDs are protected at Sync Wave `-1`.
  * **`argocd/apps/observability-monitors.yaml` [NEW] & `infrastructure/observability/monitors/` [NEW]** (`sync-wave: "3"`, `Row 9`)
    * **What it does:** Reconciles explicit `ServiceMonitor` / `PodMonitor` manifests in `namespace: monitoring` for Plane 1 components (`Cilium` Agent `:9962`, `Cilium` Operator `:9963`, `Cilium Envoy` `:9964`, `Hubble` `:9965` with **`metricRelabelings` dropping high-cardinality `query` FQDN labels on `hubble_dns_*` series — Row 9**, and `ArgoCD` Controller/Server/Repo-Server) plus `SeaweedFS` (`Master`, `Volume`, `Filer`, `S3` on `:9327`), `Knative Serving` (`controller`, `activator`, `autoscaler`, `kourier`), and `Mimir` (`:8080`), alongside declarative Grafana `ConfigMap` dashboards (`grafana_dashboard: "1"`, reconciled strictly in `namespace: monitoring` matching `searchNamespace: "monitoring"` — **Row 1**) for Cilium/Gateway API, Longhorn & SeaweedFS Storage, and LGTM Pipeline Health (zero runtime external `grafana.com` downloads).
    * **Why it is needed:** Achieves **100% platform scrape coverage with `0` `DOWN` targets (`DoD #1`)** and immutable Git-tracked cluster health dashboards (`DoD #2`) without Plane 1 CRD coupling or Hubble DNS cardinality OOMs.
* **Validation Block (Phase 5):**

List all discovered `ServiceMonitor` and `PodMonitor` resources across all cluster namespaces:
```bash
kubectl get servicemonitors,podmonitors -A
```

Query the live Prometheus Targets API in-cluster and verify **zero** active scrape targets report health other than `up` *(retained per User Row 14 disposition)*:
```bash
kubectl exec -n monitoring sts/prometheus-kube-prometheus-stack-prometheus -c prometheus -- wget -qO- http://127.0.0.1:9090/api/v1/targets?state=active
```

---

### Phase 6: North-South HTTPS Exposure at `https://grafana.lab.nkester.com` & Forecastle Discovery ([ADR-0014](../adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md))
* **Maps to DoD #2 (`Grafana dashboards displaying cluster health`):** Publishes Grafana over automated Let's Encrypt wildcard TLS (`10.10.10.18`) and auto-registers it on the Forecastle launchpad (`https://lab.nkester.com`) while keeping raw telemetry engines (`Prometheus`, `Alertmanager`, `Loki`, `Tempo`, `Mimir`, `Alloy`) strictly `ClusterIP`-only.
* **Proposed Changes:**
  * **`infrastructure/networking/gateway/grafana-httproute.yaml` [NEW], `infrastructure/networking/gateway/reference-grants.yaml` [MODIFY], & `infrastructure/networking/gateway/kustomization.yaml` [MODIFY]**
    * **What it does:**
      1. Declares `HTTPRoute/grafana` in `namespace: gateway-system` (`parentRefs: homelab-gateway/https`, `hostnames: ["grafana.lab.nkester.com"]`) with `ResponseHeaderModifier` injecting `Referrer-Policy: no-referrer` and `forecastle.stakater.com/*` discovery annotations (`group: "Observability & Security"`, inline SVG `data:image/svg+xml` icon — zero external CDN requests) forwarding to `monitoring/kube-prometheus-stack-grafana:80`.
      2. Appends `ReferenceGrant/allow-gateway-to-grafana` in `namespace: monitoring` permitting *only* `HTTPRoute`s in `gateway-system` to reference `Service/kube-prometheus-stack-grafana`.
    * **Why it is needed:** Satisfies **DoD #2** over trusted TLS 1.3 while upholding the [ADR-0014](../adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md) `from: Same` + per-service `ReferenceGrant` hostname-hijack boundary.
* **Validation Block (Phase 6):**

Verify `HTTPRoute/grafana` reports `Accepted=True` / `ResolvedRefs=True` and `ReferenceGrant/allow-gateway-to-grafana` is active in `monitoring`:
```bash
kubectl get httproute -n gateway-system grafana
```

```bash
kubectl get referencegrant -n monitoring
```

Verify `https://grafana.lab.nkester.com/api/health` returns HTTP `200` (`database: ok`) over trusted Let's Encrypt TLS with `Referrer-Policy: no-referrer`, and verify unauthenticated `/api/datasources` returns HTTP `401`:
```bash
curl -sI https://grafana.lab.nkester.com/login
```

```bash
curl -s https://grafana.lab.nkester.com/api/health
```

```bash
curl -s -o /dev/null -w "%{http_code}\n" https://grafana.lab.nkester.com/api/datasources
```

---

### Phase 7: Declarative End-to-End LGTM Telemetry Smoke Suite (`Metrics + Logs + OTLP Traces + S3 Storage`)
* **Maps to DoD #1, DoD #2 & Epic 5 DoD #1:** Empirically proves all 4 LGTM pillars (`Prometheus`, `Mimir`, `Loki`, `Tempo`, `Grafana`) end-to-end via an ephemeral Sync Wave `4` ArgoCD validation `Application`, sequenced strictly *after* Phases 2–6 report `Synced`/`Healthy`, then pruned cleanly via Git deletion.
* **Proposed Changes:**
  * **`argocd/apps/lgtm-smoke-test.yaml` [NEW — Temporary Validation App] & `infrastructure/validation/feature-5-1-smoke/` [NEW — Temporary]** (`sync-wave: "4"`, `prune: true`, `ServerSideApply=true`, `ServerSideDiff=true`)
    * **What it does:** Creates isolated `Namespace/lgtm-smoke-test` (`pod-security.kubernetes.io/enforce: restricted`) and runs a hardened non-root `Job/lgtm-telemetry-smoke` (`automountServiceAccountToken: false`, `runAsNonRoot: true`, `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`, `/bin/sh -eu`) that:
      1. Emits a deterministic structured log event (`homelab_smoke_event="feature-5-1-loki-verified"`) to `stdout` for `monitoring-agents/alloy` → `monitoring/loki` ingestion.
      2. Sends a valid OpenTelemetry OTLP/HTTP JSON trace span (`service.name="orsa-lgtm-smoke"`) to `http://alloy.monitoring-agents.svc.cluster.local:4318/v1/traces` for `monitoring-agents/alloy` → `monitoring/tempo` ingestion.
      3. Queries Prometheus (`http://kube-prometheus-stack-prometheus.monitoring.svc.cluster.local:9090/api/v1/targets`) asserting **`0` unhealthy/down targets** (`DoD #1`), queries **Mimir** (`http://mimir.monitoring.svc.cluster.local:8080/prometheus/api/v1/query?query=count(up==1)`) confirming remote-write ingestion, queries **Loki** (`http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/query_range`) confirming retrieval of the smoke pod's log event, and queries **Tempo** (`http://tempo.monitoring.svc.cluster.local:3200/api/search?tags=service.name%3Dorsa-lgtm-smoke`) confirming retrieval of the ingested distributed trace span (`Epic 5 DoD #1`).
    * **Why it is needed:** Provides deterministic, zero-imperative proof across every telemetry datapath before pruning temporary validation artifacts from Git.
* **Validation Block (Phase 7):**

Verify `Job/lgtm-telemetry-smoke` completes (`1/1`) in `namespace: lgtm-smoke-test`:
```bash
kubectl get job -n lgtm-smoke-test
```

Inspect `lgtm-telemetry-smoke` logs confirming `0` `DOWN` Prometheus targets, Mimir series count, Loki log hit, and Tempo trace ID hit:
```bash
kubectl logs -n lgtm-smoke-test job/lgtm-telemetry-smoke
```

*(Once verified and visually confirmed in Grafana at `https://grafana.lab.nkester.com` — Dashboards + Explore for Prometheus, Mimir, Loki, and Tempo — delete `argocd/apps/lgtm-smoke-test.yaml` and `infrastructure/validation/feature-5-1-smoke/` via Git commit, remove `~/homelab-backups/etcd-pre-5-1.snapshot` once healthy if no longer needed, and verify automated namespace pruning).*

```bash
kubectl get ns lgtm-smoke-test
```

---

### Phase 8: Documentation, ADR-0015 & Epic 5 Engineering Log Initialization (`Phase 8-B`)
* **Maps to Governance, Architectural Parity & Feature 5.2 Handoff (`Security Rows 5 & 8`):** Isolated documentation batch (Core Invariant #7) recording the LGTM architecture, exact Feature 5.2 `CiliumNetworkPolicy` ingress allowlist matrix across `monitoring` and `monitoring-agents`, verified runbook commands, and `epic-5.md` milestone log prior to closeout `/security-screening` and `/retrospective`.
* **Proposed Changes:**
  * **`docs/adr/0015-lgtm-observability-architecture.md` [NEW] & `docs/adr/README.md` [MODIFY]**
    * **What it does:** Records the architectural rationale for Single-Binary/Monolithic LGTM sizing on 40 GB + rotational HDD hardware, two-namespace PSA isolation (`monitoring` `restricted` vs. `monitoring-agents` `privileged`), SeaweedFS S3 chunk/block offload (`lgtm-loki`, `lgtm-tempo`, `lgtm-mimir`) with bucket-scoped ESO IAM, `Grafana Alloy` (`Apache-2.0`) replacing EOL `Promtail`, AGPLv3/Apache-2.0 FOSS governance, `prometheus-operator-crds` cascade-delete protection, and Plane 1 control-plane metrics + Talos `NetworkRuleConfig` host-firewall rules.
    * **Why it is needed:** Establishes immutable ADR lineage for Epic 5 observability decisions.
  * **`docs/architecture/10-observability-lgtm-stack.md` [NEW], `infrastructure/observability/README.md` [NEW], `docs/architecture/README.md` [MODIFY], & `docs/README.md` [MODIFY]**
    * **What it does:** Publishes the Layer III Observability blueprint, including evidence-backed Cilium WireGuard encryption scope (`pod-to-pod` vs. `hostNetwork` scrape/Gateway hops) and the complete **Feature 5.2 `CiliumNetworkPolicy` Observability Ingress Allowlist & Port Matrix** (`monitoring/prometheus` → `monitoring/mimir:8080` & target metrics ports `9100`, `9327`, `9402`, `9500`, `9962–9965`, `10250`, `10257`, `10259`, `2381`, `12345`; `monitoring-agents/alloy` → `monitoring/loki:3100` & `monitoring/tempo:4317`; workloads → `monitoring-agents/alloy:4317–4318`; `monitoring/grafana` → `9090`, `8080`, `3100`, `3200`, `9093`; `gateway-system` → `monitoring/grafana:3000`; default-deny all other East-West access — **Row 8**).
    * **Why it is needed:** Prevents documentation drift and hands Feature 5.2 an exact producer/consumer identity allowlist before default-deny policies lock down namespaces.
  * **Repository Index, Runbook & Epic 5 Log Updates:** Update [`README.md`](../../README.md), [`argocd/apps/README.md`](../../argocd/apps/README.md), [`docs/architecture/07-object-storage-foundation.md`](../architecture/07-object-storage-foundation.md), [`docs/architecture/09-ingress-and-tls.md`](../architecture/09-ingress-and-tls.md), and [`docs/runbooks/cluster-access.md`](../runbooks/cluster-access.md) (adding `https://grafana.lab.nkester.com` + verified `kubectl port-forward` fallback commands), and initialize [`docs/logs/epic-5.md`](../logs/epic-5.md) + [`docs/logs/README.md`](../logs/README.md).
    * **What it does:** Aligns all directory inventories, S3 bucket tables, Active Routable Endpoints, and Epic 5 chronological logs with live declarative state.
    * **Why it is needed:** Satisfies mandatory closeout parity checks prior to `Auditor` `/security-screening` and `/retrospective`.
* **Validation Block (Phase 8):**

Verify clean Git working tree on `17-feature-5-1-lgtm-stack-deployment` prior to closeout `/security-screening`:
```bash
git status -sb
```

---

## 5. Pre-Execution Security Screening & Risk Disposition Matrix (`/security-screening`)

1. **Primary Screening:** Audited by **`Auditor` (Claude Opus)** on 2026-12-27 against the locked Option A/A/A/A plan.
2. **Independent Second-Model Verification (`role-auditor.md` Cross-Model Check):** Reviewed and verified by **`Auditor` (Gemini Carbon)** on 2026-12-27 following user inline approvals across Rows 1–14.
   * **Gemini Carbon Cross-Model Refinements Integrated into Phases 1–8:**
     * *Multi-Node Host Firewall Coverage (Rows 3 & 10b):* Extended Talos `NetworkRuleConfig` rules for `:9100` (`node-exporter`) and `:9962, 9964, 9965` (`cilium`/`envoy`/`hubble`) to `data.talos_machine_configuration.workers` (`worker-1`, `worker-2`) in addition to `controlplane-1`, and added `talosctl get nftableschains` verification.
     * *Off-Repo `etcd` Snapshot Path (Row 4b):* Scoped `talosctl etcd snapshot` strictly outside the Git repository working tree (`~/homelab-backups/` with `chmod 600`) so binary `etcd` secret data can never be accidentally staged to public GitHub.
     * *Two-Namespace Split & `restricted` Sidecar/DNS Hygiene (Row 5):* Updated `observability-config` (Wave `1`) to pre-create both `monitoring` (`enforce: restricted`) and `monitoring-agents` (`enforce: privileged`), updated all OTLP trace endpoints (Phase 4, Phase 7, diagram) to `alloy.monitoring-agents.svc.cluster.local`, explicitly disabled `grafana.initChownData.enabled: false` and hardened `config-reloader`/Grafana sidecars for `restricted` PSA admission, enforced `hostNetwork: false` + `readOnly: true` `/var/log/pods` on Alloy, and set `automountServiceAccountToken: false` on `Loki` and `Tempo`.
     * *Row 7 vs. Row 10b Token-File Reconciliation:* Added explicit Phase 1 `helm template` check testing `kubeRBACProxy.enabled: true` alongside `arbitraryFSAccessThroughSMs.deny: true`, ensuring the fallback namespace-selector allowlist includes `monitoring-agents`.
     * *Grafana SSRF & Cookie Hardening (Row 12):* Added `editable: false` on all provisioned datasources, `GF_SECURITY_COOKIE_SAMESITE=lax`, and updated Phase 2 GitLab CI/CD Masked Variable count from 4 to 5 (`GRAFANA_SECRET_KEY`).
     * *Authoritative Roadmap Tracking (Rows 8 & 11):* Added explicit LGTM telemetry API `CiliumNetworkPolicy` isolation and `ClusterSecretStore/gitlab-secret-store` `spec.conditions` namespace allowlisting directly to **Feature 5.2** in [`docs/HomeLab_Project_Roadmap.csv`](../HomeLab_Project_Roadmap.csv) and [`README.md`](../../README.md).
   * **Residual Sweep Verdict:** Confirmed **zero additional unaddressed security vulnerabilities** across all five `/security-screening` domains (`0 CRITICAL`, `0 HIGH`, `0 MEDIUM` residual risk).

| Row | Domain | Initial Severity | Plan Target | Finding | Approved Declarative Remediation (Integrated into Phases 1–8) | User Decision | Resulting Risk |
| :---: | :--- | :---: | :--- | :--- | :--- | :---: | :---: |
| **1** | 2. IAM / RBAC | `HIGH` | Phase 3 `kube-prometheus-stack` → `grafana` | Upstream Grafana chart defaults (`rbac.namespaced: false`, sidecar `resource: both`) grant a `ClusterRole` with `get/list/watch` on `secrets` cluster-wide (exposing `external-secrets/gitlab-secret-token`). | Enforced `grafana.rbac.namespaced: true`, `sidecar.dashboards.searchNamespace: "monitoring"`, `sidecar.datasources.searchNamespace: "monitoring"`, and `sidecar.*.resource: "configmap"`. Verified via Phase 1 `helm template` and Phase 3 `kubectl auth can-i`. | **Accepted & Integrated** (Phase 1, 3, 5) | **`LOW` (`PASS`)** |
| **2** | 2. IAM / RBAC | `HIGH` | Phase 4 `alloy` DaemonSet | Upstream Alloy chart default `rbac.rules` grant cluster-wide `get/list/watch` on `secrets`. Compromise of any DaemonSet pod would expose every cluster Secret. | Overrode `alloy` RBAC strictly to read-only `pods`, `namespaces`, `nodes` (`zero` `secrets`/`configmaps` verbs), `hostNetwork: false`, and `readOnly: true` `/var/log/pods`. Verified via Phase 1 `helm template` and Phase 4 `kubectl auth can-i`. | **Approved & Integrated** (Phase 1, 4) | **`LOW` (`PASS`)** |
| **3** | 4. Network / Availability | `MEDIUM` | Decision 1 / Phase 2 `main.tf` | Binding `controller-manager`/`scheduler` to `10.10.10.51` only could break `localhost` liveness probes; host metrics ports (`2381`, `10257`, `10259`) would otherwise be reachable from VLAN 1 prior to Feature 5.2. | Added Phase 1 static-pod probe host check (`0.0.0.0` if `localhost`, else `10.10.10.51`) and declarative Talos `NetworkRuleConfig` rules on `controlplane-1` and `workers` restricting `2381`, `10257`, `10259`, `9100`, `9962–9965` to `10.10.10.51–.53/32` and `10.244.0.0/16`, verified by `talosctl get nftableschains` + expected-failure `curl`. | **Approved & Integrated** (Phase 1, 2) | **`LOW` (`PASS`)** |
| **4** | 5. IaC State Safety | `MEDIUM` | Phase 2 `talos_machine.controlplane` | Single-member `etcd`: malformed `listen-metrics-urls` or unintended `image` replacement risks control-plane outage prior to Feature 5.3 Velero. | Added mandatory Phase 2 gates: (a) `tofu plan` showing `machine_configuration`/Helm changes only (`0` `image` diff, `0 to destroy`); (b) read-only off-repo `talosctl etcd snapshot ~/homelab-backups/etcd-pre-5-1.snapshot` (`chmod 600`); (c) `talosctl health` + `kubectl get --raw /readyz` post-apply. | **Approved & Integrated** (Phase 2) | **`LOW` (`PASS`)** |
| **5** | 3. Pod Hardening (PSA) | `MEDIUM` | Phase 2–4 Namespaces | Labeling all of `monitoring` `enforce: privileged` removes Pod Security Admission guardrails from Grafana, Mimir, Loki, Tempo, and Prometheus. | Split node DaemonSets (`prometheus-node-exporter` via `namespaceOverride`, `alloy`) into `Namespace/monitoring-agents` (`enforce: privileged`) and hardened `Namespace/monitoring` to `enforce: restricted` (including sidecars, `initChownData: false`, and `automountServiceAccountToken: false` on Mimir/Loki/Tempo). | **Approved & Integrated** (Phase 2, 3, 4, 7, 8) | **`LOW` (`PASS`)** |
| **6** | 2. IAM / RBAC | `MEDIUM` | Phase 3 `kube-state-metrics` | Default KSM collectors include `secrets`, granting its `ClusterRole` `list/watch` across all cluster Secrets. | Explicitly configured `kube-state-metrics.collectors` omitting `secrets` and `configmaps`. | **Approved & Integrated** (Phase 3) | **`LOW` (`PASS`)** |
| **7** | 2. IAM / Scrape SSRF | `MEDIUM` | Phase 3 `*SelectorNilUsesHelmValues: false` | Cluster-wide monitor discovery with `arbitraryFSAccessThroughSMs.deny: false` allows arbitrary file reads via `ServiceMonitor` `bearerTokenFile` once multi-user namespaces arrive in Epic 6. | Set `enableAdminAPI: false`; enabled `arbitraryFSAccessThroughSMs.deny: true` (verified in Phase 1 against `kubeRBACProxy` / control-plane monitors, with fallback platform-namespace allowlist including `monitoring` & `monitoring-agents` tracked to Feature 6.2). | **Approved & Integrated** (Phase 1, 3) | **`LOW` (`PASS`)** |
| **8** | 4. East-West Auth | `MEDIUM` | Phases 3–4 Telemetry `ClusterIP` APIs | Mimir, Loki, Tempo, Prometheus, and Alertmanager `ClusterIP` endpoints run unauthenticated (`auth_enabled: false`) on the flat pod network until default-deny policies land. | Accepted interim pod-network risk; recorded full producer/consumer ingress allowlist matrix in Phase 8 (`10-observability-lgtm-stack.md`) and added explicit DoD tracking to **Feature 5.2** in `HomeLab_Project_Roadmap.csv` and `README.md`. | **Approved (Tracked to Feature 5.2)** | **`LOW`** *(Tracked to Feature 5.2)* |
| **9** | 3. DoS / Explicit Limits | `MEDIUM` | Phase 3 & 5 `kube-prometheus-stack` & Hubble | Missing explicit component `resources` (Core Invariant #10) and high-cardinality Hubble `dns:query` metrics risk OOMs on `8–12 GB` worker nodes. | Declared explicit CPU/RAM requests & limits on all `kube-prometheus-stack` components, `enforcedSampleLimit: 15000` / `enforcedLabelLimit: 64`, and Hubble `ServiceMonitor` `metricRelabelings` dropping `hubble_dns_*` FQDN query labels. | **Approved & Integrated** (Phase 3, 5) | **`LOW` (`PASS`)** |
| **10** | 4. Data Exposure | `MEDIUM` *(Pre-existing)* | Phase 2 & 4 Alloy + Host Exporters | (a) Alloy tailing `gitlab-runner` CI build pods could persist leaked CI stdout secrets in Loki/S3. (b) Host-networked `:9100` / `:9962–9965` ports were unauthenticated on node IPs. | (a) Added `discovery.relabel` `drop` rules in Alloy excluding `gitlab-runner` CI job pods and credential init containers. (b) Added `:9100` & `:9962–9965` to Talos `NetworkRuleConfig` across all 3 nodes and enabled `prometheus-node-exporter.kubeRBACProxy.enabled: true`. | **Approved & Integrated** (Phase 2, 3, 4) | **`LOW` (`PASS`)** |
| **11** | 1. Secrets Governance | `MEDIUM` *(Pre-existing)* | `ClusterSecretStore/gitlab-secret-store` | `gitlab-secret-store` currently omits `spec.conditions[].namespaces`, permitting any namespace with `ExternalSecret` write access to pull GitLab CI/CD variables. | Deferred per user direction to **Feature 5.2**; added explicit **DoD #6** (`ClusterSecretStore/gitlab-secret-store` `spec.conditions` namespace allowlist) to Feature 5.2 in `HomeLab_Project_Roadmap.csv` and `README.md`. | **Deferred — Tracked to Feature 5.2** | **`LOW`** *(Tracked to Feature 5.2 DoD #6)* |
| **12** | 3. App Hardening | `LOW` | Phase 2 & 3 Grafana | Default `security.secret_key`, `cookie_secure: false`, Gravatar beacons, and mutable datasources weaken Grafana session/SSRF posture. | Added 5th ESO Masked Variable `GRAFANA_SECRET_KEY` (`GF_SECURITY_SECRET_KEY`), `GF_SERVER_ROOT_URL=https://grafana.lab.nkester.com`, `GF_SECURITY_COOKIE_SECURE=true`, `GF_SECURITY_COOKIE_SAMESITE=lax`, `GF_SECURITY_DISABLE_GRAVATAR=true`, and `editable: false` datasources. | **Approved & Integrated** (Phase 2, 3) | **`INFO` (`PASS`)** |
| **13** | 3. Supply Chain | `LOW` | Phase 3 `Mimir` `StatefulSet` | Tag-only Docker Hub image reference on custom `Mimir` `StatefulSet` is mutable. | Mandated immutable `grafana/mimir:<tag>@sha256:<digest>` pin resolved in Phase 1 and governed under the Section 2.2 sync contract. | **Approved & Integrated** (Phase 1, 3) | **`INFO` (`PASS`)** |
| **14** | 5. GitOps Governance | `LOW` | Phase 5 Validation | Read-only `kubectl exec ... wget` targets check noted outside strict `get/describe/logs/top/explain` verb list. | Retained read-only `kubectl exec` targets API check in Phase 5 per explicit user risk acceptance (matching Feature 4.4 `cilium-dbg` inspection precedent), supplemented by Phase 7 declarative `Job/lgtm-telemetry-smoke`. | **Accepted As-Is by User** | **`INFO` (`PASS`)** |
| **15** | 1. Zero-Token-in-Git | `INFO` | Plan-Wide | All credentials flow via ESO (`grafana-admin-credentials`, `lgtm-s3-credentials`, `-config.expand-env=true`), `STATE_NAME` hard-pinned, CRD app protected (`prune: false`, no finalizer, `Prune=false,Delete=false`), and Grafana gated behind `from: Same` + `ReferenceGrant`. | Baseline verified compliant across both Opus and Carbon audits. | **Verified** | **`INFO` (`PASS`)** |

---

## 6. Gate Check Status — **APPROVED & CLEARED FOR COMMIT / `Builder` PHASE 1 EXECUTION**

* **Decisions 1–4:** **Locked — Option A / Option A / Option A / Option A** (2026-12-27).
* **Pre-Execution Security Screening (`Rows 1–15`):** **Cleared (`0 CRITICAL`, `0 HIGH`, `0 MEDIUM` Residual Risk)** — Audited by `Auditor` (**Claude Opus**) and independently verified/refined by `Auditor` (**Gemini Carbon**). Rows 1–7, 9–10, and 12–13 are integrated directly into Phases 1–8; Row 8 (interim East-West telemetry allowlists) and Row 11 (`ClusterSecretStore` namespace allowlist) are formally tracked under **Feature 5.2** in [`docs/HomeLab_Project_Roadmap.csv`](../HomeLab_Project_Roadmap.csv) and [`README.md`](../../README.md); Row 14 is accepted as-is by user.
* **Pre-Phase-2 Operator Checklist (Verified During Phase 1):** Confirm `tofu` is on interactive shell `PATH`, confirm zero physical hardware/firmware changes since Feature 4.4, and prepare the **5** Masked GitLab CI/CD Variables (`GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`, `GRAFANA_SECRET_KEY`, `S3_LGTM_ACCESS_KEY`, `S3_LGTM_SECRET_KEY`) when prompted in Phase 2.
