# ADR-0015: LGTM Observability Stack Architecture (Mimir, Loki, Tempo, Grafana, Prometheus & Alloy)

* **Status:** Accepted
* **Date:** 2026-12-27
* **Author:** Neil Kester

## 1. Context
Entering **Epic 5 (`Observability & Security Posture`)**, the 3-node bare-metal Talos Linux cluster (`40 GB` total RAM across `controlplane-1` `20 GB`, `worker-1` `12 GB`, and `worker-2` `8 GB`; rotational SATA HDD Longhorn pool) lacked unified metrics, log aggregation, distributed tracing, and control-plane telemetry. Four architectural constraints shaped **Feature 5.1 (`LGTM Stack Deployment`)**:

1. **Talos Control-Plane & Host-Network Metrics Exposure:** Talos binds `kube-controller-manager` (`:10257`), `kube-scheduler` (`:10259`), and `etcd` (`:2381`) to `127.0.0.1` by default, blocking in-cluster Prometheus scraping. Exposing them on node IPs without host firewalling would also expose plain-HTTP metrics (`etcd :2381`, Cilium `:9962–9965`, `node-exporter :9100`) to VLAN 1 prior to Feature 5.2 network policies.
2. **Memory & Rotational-HDD Footprint:** Upstream `mimir-distributed` deploys 15+ microservices that exceed the cluster's `40 GB` RAM budget and cause random-I/O contention on rotational SATA HDDs.
3. **Promtail End-of-Life (EOL):** Grafana Labs reached EOL for `Promtail` in March 2026; a single FOSS collector supporting both Kubernetes log tailing and OTLP distributed traces was required without granting cluster-wide `secrets` RBAC or mounting host filesystems.
4. **Prometheus Operator CRD Lifecycle Governance:** Bundling `monitoring.coreos.com/v1` CRDs inside `kube-prometheus-stack` risks ArgoCD prune-cascade deletion of all `ServiceMonitor`, `PodMonitor`, and `PrometheusRule` resources during chart upgrades or accidental removal.

## 2. Decision

1. **Talos Control-Plane Metrics + Multi-Node `NetworkRuleConfig` Host Firewall (Decision 1, Option A):**
   * Bind `controllerManager` (`:10257`) and `scheduler` (`:10259`) to `0.0.0.0` (preserving verified `localhost` static-pod liveness probes) and `etcd` `listen-metrics-urls` to `http://127.0.0.1:2381,http://10.10.10.51:2381` in Plane 1 OpenTofu (`infrastructure/bootstrap/main.tf`).
   * Enforce kernel-level Talos `NetworkRuleConfig` (`nftables`) ingress allowlists on all 3 nodes (`controlplane-1`: `2381, 10257, 10259, 9100, 9962–9965`; `worker-1`/`worker-2`: `9100, 9962–9965`), permitting ingress exclusively from node IPs (`10.10.10.51–53/32`) and the pod CIDR (`10.244.0.0/16`).
   * Enable Cilium Agent/Envoy/Operator (`:9962–9965`) and ArgoCD metrics ports in `main.tf` with `serviceMonitor.enabled: false` so Plane 2 (`observability-monitors`) owns all `ServiceMonitor` CRs.

2. **Monolithic Mimir (`StatefulSet`) + 48h Prometheus Edge + SeaweedFS S3 (Decision 2, Option A):**
   * Run `kube-prometheus-stack` (`96.11.0`, `Apache-2.0`) Prometheus with short `48h` / `8GB` local Longhorn retention, `arbitraryFSAccessThroughSMs.deny: true`, `enableAdminAPI: false`, and `enforcedSampleLimit: 120000`, streaming long-term series via `remoteWrite` to a custom **Monolithic Grafana Mimir** (`-target=all`) `StatefulSet` pinned by immutable `linux/amd64` digest (`docker.io/grafana/mimir:3.2.7@sha256:6d2550b38c443e4f6b93af5b4fa675ffd6053f1415bc850cd59093f9d3f48069`).
   * Deploy **Loki** (`22.8.0` / `3.7.11`, `Monolithic`, TSDB `v13`) and **Tempo** (`3.2.2` / `3.1.2`, `SingleBinary`) via native ArgoCD Helm, persisting all three telemetry pillars to dedicated **SeaweedFS S3** buckets (`lgtm-mimir`, `lgtm-loki`, `lgtm-tempo`) under a single bucket-scoped ESO IAM identity (`lgtm-observability`, `region: homelab-local`).
   * Apply soft `nodeAffinity` keeping stateful observability backends (`prometheus-0`, `mimir-0`, `loki-0`, `tempo-0`, `alertmanager-0`) on `controlplane-1` (`20 GB`) and `worker-1` (`12 GB`), protecting `worker-2` (`8 GB`).

3. **Grafana Alloy DaemonSet Replacing EOL Promtail (Decision 3, Option A):**
   * Deploy official **Grafana Alloy** (`1.17.0` / `v1.23.0`, `Apache-2.0`) in an isolated **`monitoring-agents`** namespace (`PodSecurity: privileged`) alongside `prometheus-node-exporter`, allowing the primary **`monitoring`** namespace to enforce **`PodSecurity: restricted`**.
   * Collect pod logs via Kubernetes API (`loki.source.kubernetes`, `mounts.varlog: false`, zero `hostPath` mounts) with minimal RBAC (`pods`, `pods/log`, `namespaces`, `nodes` only—zero `secrets`/`configmaps`), dropping `gitlab-runner` build pods (CI secret leakage prevention) and non-`Running` pod phases (`Pending|Succeeded|Failed|Unknown`).
   * Expose cluster-internal OTLP gRPC (`:4317`) and HTTP (`:4318`) receivers on `alloy.monitoring-agents.svc.cluster.local` forwarding traces to Tempo.

4. **Decoupled Sync Wave `-1` `prometheus-operator-crds` (Decision 4, Option A):**
   * Manage `monitoring.coreos.com/v1` CRDs via dedicated `argocd/apps/prometheus-operator-crds.yaml` (`34.0.0`, Sync Wave `-1`, `prune: false`, no finalizer, `ServerSideApply=true`, `ServerSideDiff=true`) with `crds.enabled: false` on `kube-prometheus-stack`, preventing accidental CRD garbage-collection cascades.

5. **Security-Screening Adjustments & Tracked Feature 5.2 Deferrals:**
   * Strip cluster-wide `secrets` RBAC from Grafana (`rbac.namespaced: true`, `configmap`-only sidecars), Alloy, and `kube-state-metrics` (explicit collector allowlist omitting `secrets`/`configmaps`).
   * Disable `prometheus-node-exporter.kubeRBACProxy` because its upstream `ServiceMonitor` requires `bearerTokenFile`, which conflicts with `arbitraryFSAccessThroughSMs.deny: true`; TCP `:9100` remains gated at kernel `nftables` by Talos `NetworkRuleConfig` on all 3 nodes.
   * Track East-West LGTM `CiliumNetworkPolicy` allowlists (Row 8) and `ClusterSecretStore/gitlab-secret-store` namespace `spec.conditions` (Row 11) explicitly to **Feature 5.2**.

## 3. Consequences
* **Positive:** Full-stack FOSS observability (metrics, logs, traces, and control-plane health) with `53 UP / 0 DOWN` scrape targets and `https://grafana.lab.nkester.com` live over Let's Encrypt TLS; zero cluster-wide `secrets` RBAC on Grafana, Alloy, or KSM; `restricted` PSA across all stateful LGTM backends; durable S3-backed retention on SeaweedFS without saturating Longhorn HDDs or `worker-2` RAM.
* **Negative / Trade-Offs:** Monolithic single-replica Mimir/Loki/Tempo (`replication_factor: 1`) accept brief ingestion gaps during single-pod restarts (mitigated by Prometheus 48h local WAL and Longhorn 2x block replication); internal LGTM APIs remain unauthenticated on `ClusterIP` until **Feature 5.2** enforces East-West `CiliumNetworkPolicy` allowlists and **Feature 5.4** adds internal mTLS.
