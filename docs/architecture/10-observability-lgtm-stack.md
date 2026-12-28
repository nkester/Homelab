# Architecture Blueprint: LGTM Observability Stack

## 1. Abstract
* **Purpose:** Delivers a strictly FOSS, GitOps-managed observability platform combining **Loki** (logs), **Grafana** (visualization), **Tempo** (distributed traces), **Mimir** (long-term metrics), **Prometheus** (`kube-prometheus-stack` short-term scraping & alerting), and **Grafana Alloy** (unified log & OTLP trace collector), backed by **SeaweedFS S3** object storage and exposed at `https://grafana.lab.nkester.com`.
* **Platform Tier:** Layer III (Management & Observability Plane)
* **Owner:** Platform Engineering
* **ADR:** [ADR-0015](../adr/0015-lgtm-observability-architecture.md)

---

## 2. The LGTM + Prometheus + Alloy Technology Stack

Observability rests on **three telemetry pillars**—**Metrics** (numeric time-series), **Logs** (timestamped event records), and **Traces** (end-to-end request spans across services)—unified in a single query and dashboard layer. Each component in this stack has a distinct responsibility:

| Component | Pillar / Role | License | Why It Exists in This Architecture |
| :--- | :--- | :--- | :--- |
| **Prometheus** (`kube-prometheus-stack`) | **Edge Metrics Scraper & Alerting** | Apache-2.0 | Runs inside the cluster to actively scrape `/metrics` HTTP endpoints every 30s (Kubernetes API server, `etcd`, `scheduler`, `controller-manager`, Cilium/Hubble, Longhorn, SeaweedFS, ArgoCD, and node exporters). Holds a fast **48-hour local WAL** on Longhorn and streams all series via `remote_write` to Mimir. |
| **Grafana Mimir** (`-target=all`) | **Long-Term Metrics Engine** (`M` in LGTM) | AGPL-3.0 | Prometheus is designed for short-term local scraping rather than durable multi-week object storage. Mimir receives Prometheus `remote_write` streams, compacts TSDB blocks, and persists **30 days** of metrics durably into **SeaweedFS S3 (`lgtm-mimir`)** while exposing a PromQL-compatible query API to Grafana. |
| **Grafana Loki** (`Monolithic`) | **Log Aggregation Engine** (`L` in LGTM) | AGPL-3.0 | Indexes only structured Kubernetes metadata labels (`namespace`, `pod`, `container`, `node`) rather than full-text log bodies—keeping RAM and rotational-HDD usage tiny compared to Elasticsearch. Stores compressed log chunks and TSDB `v13` indexes in **SeaweedFS S3 (`lgtm-loki`)** with **30-day** retention. |
| **Grafana Tempo** (`SingleBinary`) | **Distributed Tracing Backend** (`T` in LGTM) | AGPL-3.0 | Receives OpenTelemetry (OTLP) trace spans representing multi-service request flows (e.g., Knative functions, Argo Workflows, future ORSA pipelines) and persists trace blocks directly into **SeaweedFS S3 (`lgtm-tempo`)** with **30-day (`720h`)** retention (`TraceQL` searchable in Grafana). |
| **Grafana** | **Unified Visualization & Explore UI** (`G` in LGTM) | AGPL-3.0 | Single pane of glass at `https://grafana.lab.nkester.com` with pre-provisioned datasources for **Prometheus** (live 48h), **Mimir** (30d long-term), **Loki** (logs), and **Tempo** (traces), enabling side-by-side correlation of metrics, logs, and traces across the entire cluster. |
| **Grafana Alloy** (`DaemonSet`) | **Unified Telemetry Collector** (Promtail EOL Replacement) | Apache-2.0 | Runs one lightweight agent pod per bare-metal node in `monitoring-agents`. Tails running pod logs via the Kubernetes API (`pods/log`, zero `hostPath` mounts) to push to **Loki**, and exposes cluster-internal OTLP receivers (`:4317` gRPC / `:4318` HTTP) to forward distributed traces to **Tempo**. |
| **Supporting Exporters** (`kube-state-metrics`, `node-exporter`, `Alertmanager`) | **Cluster State, OS Hardware & Alert Routing** | Apache-2.0 | `node-exporter` exposes bare-metal CPU, RAM, disk, and NIC metrics on each Talos node; `kube-state-metrics` converts Kubernetes API objects (Deployments, Nodes, Pods) into metrics; `Alertmanager` deduplicates and routes Prometheus firing alerts. |

---

## 3. Logical Architecture & Telemetry Dataflow

```mermaid
flowchart TD
    subgraph Sources["Cluster Telemetry Sources (3-Node Bare-Metal Talos Enclave)"]
        CP["Control Plane (controlplane-1)<br/>apiserver :6443 | etcd :2381<br/>controller-mgr :10257 | scheduler :10259"]
        CNI["Cilium &amp; Hubble (:9962-9965)<br/>ArgoCD | Longhorn | SeaweedFS | KSM"]
        NE["node-exporter DaemonSet (:9100)<br/>(Namespace: monitoring-agents)"]
        Pods["Running Cluster Pods<br/>(Excludes gitlab-runner CI pods)"]
        OTLP["Instrumented Workloads<br/>(OTLP gRPC :4317 / HTTP :4318)"]
    end

    subgraph Agents["Namespace: monitoring-agents (PSA: privileged)"]
        Alloy["Grafana Alloy DaemonSet (3/3)<br/>loki.source.kubernetes + otelcol.receiver.otlp"]
    end

    subgraph Core["Namespace: monitoring (PSA: restricted)"]
        Prom["Prometheus (48h / 8GB WAL)<br/>arbitraryFSAccess: deny | limit: 120k"]
        AM["Alertmanager (:9093)"]
        Mimir["Grafana Mimir (:8080)<br/>Monolithic StatefulSet (30d)"]
        Loki["Grafana Loki (:3100)<br/>Monolithic TSDB v13 (30d)"]
        Tempo["Grafana Tempo (:3200 / :4317)<br/>SingleBinary (30d)"]
        Graf["Grafana (:80)<br/>Namespaced RBAC (Zero Cluster Secrets)"]
    end

    subgraph Storage["Layer III: Storage Foundation"]
        S3["SeaweedFS S3 (:8333)<br/>Buckets: lgtm-mimir | lgtm-loki | lgtm-tempo<br/>IAM: lgtm-observability (ESO)"]
        LH["Longhorn CSI (2x Replicated Block PVCs)"]
    end

    subgraph Edge["North-South HTTPS Edge"]
        GW["Cilium Gateway (10.10.10.18:443)<br/>https://grafana.lab.nkester.com"]
    end

    CP & CNI & NE -->|"Scraped every 30s"| Prom
    Prom -->|"Alerts"| AM
    Prom -->|"remote_write"| Mimir
    Pods -->|"K8s pods/log API"| Alloy
    OTLP -->|"OTLP"| Alloy
    Alloy -->|"HTTP Push :3100"| Loki
    Alloy -->|"OTLP gRPC :4317"| Tempo
    Mimir & Loki & Tempo -->|"SigV4 S3 (Durable Retention)"| S3
    S3 -->|"Master/Filer/Volume PVCs"| LH
    Prom & Graf -->|"Direct RWO PVCs (48h TSDB / SQLite)"| LH
    Mimir & Loki & Tempo -.->|"5Gi RWO PVCs (Local WAL / Scratch)"| LH
    Graf -->|"PromQL / LogQL / TraceQL"| Prom & Mimir & Loki & Tempo
    GW -->|"ReferenceGrant"| Graf
```

---

## 4. Implementation Details & Version Pins

### 4.1 Sync Wave & ArgoCD Application Map

| Sync Wave | ArgoCD Application | Source / Pinned Version | Target Namespace | Purpose |
| :---: | :--- | :--- | :--- | :--- |
| **`-1`** | `prometheus-operator-crds` | `prometheus-community/prometheus-operator-crds` **`34.0.0`** (`v0.96.0`) | `monitoring` | Owns `monitoring.coreos.com/v1` CRDs (`prune: false`, no finalizer, `Prune=false,Delete=false`). |
| **`1`** | `observability-config` | `infrastructure/observability/config/` | `monitoring`, `monitoring-agents` | Declares split PSA namespaces and ESO `ExternalSecret`s (`grafana-admin-credentials`, `lgtm-s3-credentials`). |
| **`2`** | `mimir` | `infrastructure/observability/mimir/` (`grafana/mimir:3.2.7@sha256:6d2550b3...`) | `monitoring` | Custom Monolithic Mimir `StatefulSet` (`5Gi` Longhorn PVC, `workingDir: /data`, `readOnlyRootFilesystem: true`). |
| **`2`** | `kube-prometheus-stack` | `prometheus-community/kube-prometheus-stack` **`96.11.0`** (`v0.96.0`) | `monitoring` (`node-exporter` → `monitoring-agents`) | Prometheus, Alertmanager, Grafana (`13.4.1`), Operator, `kube-state-metrics`, `node-exporter`. |
| **`2`** | `loki` | `grafana-community/loki` **`22.8.0`** (`3.7.11`) | `monitoring` | Monolithic Loki (`SingleBinary`, `5Gi` Longhorn PVC, TSDB `v13`, 30d S3 `lgtm-loki`). |
| **`2`** | `tempo` | `grafana-community/tempo` **`3.2.2`** (`3.1.2`) | `monitoring` | SingleBinary Tempo (`5Gi` Longhorn PVC, OTLP gRPC/HTTP, 30d S3 `lgtm-tempo`). |
| **`3`** | `alloy` | `grafana/alloy` **`1.17.0`** (`v1.23.0`) | `monitoring-agents` | Unified log (`loki.source.kubernetes`) & OTLP trace (`:4317/:4318`) DaemonSet (non-root, `readOnlyRootFilesystem: true`). |
| **`3`** | `gateway-routes` | `infrastructure/networking/gateway/grafana-httproute.yaml` | `gateway-system`, `monitoring` | HTTPS route `https://grafana.lab.nkester.com` + `ReferenceGrant/allow-gateway-to-grafana`. |
| **`3`** | `observability-monitors` | `infrastructure/observability/monitors/` | `monitoring` | `ServiceMonitor`/`PodMonitor` CRs for Cilium/Hubble, ArgoCD, Longhorn, SeaweedFS, `cert-manager`, Mimir, Loki, Tempo, Alloy + custom **ORSA Homelab Platform & LGTM Health** Grafana dashboard. |

### 4.2 SeaweedFS S3 Buckets & ESO Secret Flow
All LGTM credentials originate in Masked GitLab CI/CD Variables (`GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`, `GRAFANA_SECRET_KEY`, `S3_LGTM_ACCESS_KEY`, `S3_LGTM_SECRET_KEY`) and hydrate via ESO `ClusterSecretStore/gitlab-secret-store`:
* **Dedicated Buckets (`argocd/apps/seaweedfs.yaml`):** `lgtm-mimir` (with separate `blocks`, `ruler`, and `alertmanager` S3 prefixes), `lgtm-loki`, and `lgtm-tempo`.
* **Bucket-Scoped IAM (`infrastructure/storage/seaweedfs/s3-external-secret.yaml`):** Identity `lgtm-observability` holds `Read`/`Write`/`List` strictly scoped to `lgtm-loki`, `lgtm-tempo`, and `lgtm-mimir` (zero access to `argo-artifacts` or `velero-backups`).

### 4.3 Hardware-Aware Placement & Cardinality Controls
* **Protecting `worker-2` (`8 GB` RAM):** Soft `nodeAffinity` pins `prometheus-0`, `mimir-0`, `loki-0`, `tempo-0`, and `alertmanager-0` to `controlplane-1` (`20 GB`) and `worker-1` (`12 GB`).
* **Cardinality & DoS Bounds:** Prometheus enforces `enforcedSampleLimit: 120000` (accommodating `kube-apiserver`'s `~77k` histogram series with headroom) and `enforcedLabelLimit: 64`. Hubble `PodMonitor` applies `labeldrop` on `query` to prevent DNS query-name cardinality explosions.

---

## 5. Security Posture, WireGuard Scope & Feature 5.2 Port Matrix

### 5.1 Split Pod Security Admission & Least-Privilege RBAC
* **`monitoring` (`enforce: restricted`):** Every stateful LGTM pod runs `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault`, and `readOnlyRootFilesystem: true`.
* **`monitoring-agents` (`enforce: privileged`):** Isolates `prometheus-node-exporter` (host PID/network/sysfs) and `alloy` DaemonSet from stateful backends. Although `monitoring-agents` allows privileged admission for `node-exporter`, `alloy` and its `configReloader` sidecar explicitly enforce non-root `securityContext` (`runAsNonRoot: true`, `readOnlyRootFilesystem: true`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault`) with zero `hostPath` mounts.
* **Zero Cluster-Wide `secrets` RBAC:** Verified via `kubectl auth can-i`:
  * Grafana (`rbac.namespaced: true`, `configmap`-only sidecars): **no** cluster-wide `secrets` access; `GF_SECURITY_COOKIE_SECURE=true`, `GF_SECURITY_DISABLE_GRAVATAR=true`, `GF_SECURITY_SECRET_KEY` via ESO.
  * Alloy (`rbac.rules` explicit override): **only** `pods`, `pods/log`, `namespaces`, `nodes` (`get/list/watch`); **no** `secrets` or `configmaps`.
  * `kube-state-metrics`: explicit `collectors` allowlist omitting `secrets` and `configmaps` (`can-i list secrets` = `no`).
  * Prometheus: `arbitraryFSAccessThroughSMs.deny: true` and `enableAdminAPI: false`.
* **CI & Workflow Secret Hygiene:** Alloy drops `gitlab-runner` namespace pods and `argo-workflows` `init`/`wait` sidecar containers before log shipping so raw CI/S3 stdout cannot persist into Loki/S3.

### 5.2 Cilium WireGuard Encryption Scope & Talos Host Firewall
* **Encrypted (`cilium_wg0` WireGuard):** All cross-node **pod-to-pod** telemetry traffic—Prometheus → Mimir, Alloy → Loki/Tempo, Mimir/Loki/Tempo → SeaweedFS S3, Grafana → Mimir/Loki/Tempo—is transparently encrypted at the kernel eBPF datapath layer.
* **Plaintext Host-Network Hops (Host-Firewalled):** Because `cilium` runs `encryption.nodeEncryption: false`, host-networked scrapes (`controlplane-1` `etcd :2381`, `controller-manager :10257`, `scheduler :10259`, Cilium/Hubble `:9962–9965`, `node-exporter :9100`) and `cilium-envoy` → Grafana hops traverse VLAN 10 plaintext. All exposed host metrics ports are gated at kernel `nftables` by Talos `NetworkRuleConfig` (`infrastructure/bootstrap/main.tf`), allowing ingress **only** from `10.10.10.51–53/32` and `10.244.0.0/16` (empirically verified: external VLAN 1 `curl` to `10.10.10.51:2381` times out). Internal service mTLS is tracked to **Feature 5.4**.

### 5.3 Feature 5.2 `CiliumNetworkPolicy` Observability Allowlist & Host-Network Egress Matrix
Internal LGTM APIs run with `multitenancy_enabled: false` / `auth_enabled: false` on `ClusterIP` pending **Feature 5.2** Zero-Trust East-West policies. Feature 5.2 must enforce **two complementary policy layers**:

1. **Pod-Network Ingress Allowlists (`CiliumNetworkPolicy` in `monitoring` & `monitoring-agents`, default-deny all else):**

| Target Namespace / Workload | Port / Proto | Allowed Source Namespace / Workload | Purpose |
| :--- | :--- | :--- | :--- |
| `monitoring` / `mimir` | `8080/TCP` | `monitoring/prometheus`, `monitoring/grafana` | Prometheus `remote_write` push & Grafana PromQL query (blocks `/ingester/shutdown`, `/flush` from all other pods) |
| `monitoring` / `loki` | `3100/TCP` | `monitoring-agents/alloy`, `monitoring/grafana` | Alloy log ingestion & Grafana LogQL query |
| `monitoring` / `tempo` | `4317/TCP`, `4318/TCP` | `monitoring-agents/alloy` | OTLP gRPC/HTTP trace ingestion |
| `monitoring` / `tempo` | `3200/TCP` | `monitoring/grafana`, `monitoring/prometheus` | Grafana TraceQL query & Prometheus metrics scrape |
| `monitoring` / `prometheus` | `9090/TCP` | `monitoring/grafana` | Grafana PromQL query |
| `monitoring` / `alertmanager` | `9093/TCP` | `monitoring/prometheus`, `monitoring/grafana` | Alert firing & silence inspection |
| `monitoring` / `grafana` | `3000/TCP` (`svc:80`) | `gateway-system` / Cilium Envoy (`host`/`ingress`) | North-South HTTPS (`https://grafana.lab.nkester.com`) |
| `monitoring-agents` / `alloy` | `4317/TCP`, `4318/TCP` | Cluster workload namespaces (allowlisted per app) | OTLP trace ingestion from instrumented services |
| `monitoring-agents` / `alloy` | `12345/TCP` | `monitoring/prometheus` | Alloy self-metrics scrape |

2. **Host-Network Metrics Protection (Workload-Namespace Egress Deny + Optional Cilium Host Firewall):**
   * Because `etcd` (`:2381`), `kube-controller-manager` (`:10257`), `kube-scheduler` (`:10259`), Cilium/Hubble (`:9962–9965`), and `prometheus-node-exporter` (`:9100`) bind to **`hostNetwork` / node IPs**, standard pod-selector ingress `CiliumNetworkPolicy` rules do **not** filter traffic to them, and Talos `NetworkRuleConfig` permits the pod CIDR (`10.244.0.0/16`) so Prometheus can scrape across restarts.
   * **Feature 5.2 Requirement:** Enforce **default-deny egress `CiliumNetworkPolicy`** on all non-monitoring workload namespaces (explicitly denying egress to `toEntities: [host, remote-node]` and node IPs `10.10.10.51–53/32` on ports `2381, 9100, 9962–9965, 10257, 10259`, while granting `monitoring/prometheus` egress to those host metrics ports)—and optionally layer Cilium `hostFirewall.enabled: true` (`CiliumClusterwideNetworkPolicy` with `nodeSelector`) for defense-in-depth at the node ingress layer.

---

## 6. Verification & Validation (DoD)

Verify all observability ArgoCD applications are `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd prometheus-operator-crds observability-config mimir kube-prometheus-stack loki tempo alloy observability-monitors gateway-routes
```

Verify all pods in `monitoring` and `monitoring-agents` are `Running`:
```bash
kubectl get pods -n monitoring -o wide
```

```bash
kubectl get pods -n monitoring-agents -o wide
```

Verify zero cluster-wide `secrets` RBAC for Grafana and Alloy (both must return `no`):
```bash
kubectl auth can-i list secrets --all-namespaces --as=system:serviceaccount:monitoring:kube-prometheus-stack-grafana
```

```bash
kubectl auth can-i list secrets --all-namespaces --as=system:serviceaccount:monitoring-agents:alloy
```

Verify North-South HTTPS Grafana login endpoint (`HTTP 200`):
```bash
curl -s -o /dev/null -w "%{http_code}\n" https://grafana.lab.nkester.com/login
```
