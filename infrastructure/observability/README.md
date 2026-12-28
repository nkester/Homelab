# Observability Infrastructure (`/infrastructure/observability`)

## Purpose
Declarative manifests supporting the **LGTM Observability Stack** (**Loki**, **Grafana**, **Tempo**, **Mimir**, **Prometheus**, and **Grafana Alloy**). Third-party Helm charts are rendered natively by ArgoCD (`argocd/apps/`); this directory holds the platform-owned namespaces, ESO secrets, custom Monolithic Mimir `StatefulSet`, `ServiceMonitor`/`PodMonitor` bindings, and custom Grafana dashboards.

For the full architectural deep dive, WireGuard encryption scope, and Feature 5.2 `CiliumNetworkPolicy` port matrix, see [10-observability-lgtm-stack.md](../../docs/architecture/10-observability-lgtm-stack.md) and [ADR-0015](../../docs/adr/0015-lgtm-observability-architecture.md).

## Stack Component Overview

| Technology | Role | Storage Backend | Namespace |
| :--- | :--- | :--- | :--- |
| **Prometheus** (`kube-prometheus-stack`) | Active 30s metrics scraping, 48h edge WAL, alerting | Longhorn PVC (`8GB` WAL) + `remote_write` → Mimir | `monitoring` (`restricted`) |
| **Grafana Mimir** (`-target=all`) | 30-day long-term PromQL metrics store | SeaweedFS S3 (`lgtm-mimir`) + `5Gi` scratch PVC | `monitoring` (`restricted`) |
| **Grafana Loki** (`Monolithic`) | 30-day label-indexed log aggregation (TSDB `v13`) | SeaweedFS S3 (`lgtm-loki`) + `5Gi` scratch PVC | `monitoring` (`restricted`) |
| **Grafana Tempo** (`SingleBinary`) | 30-day (`720h`) OTLP distributed tracing backend | SeaweedFS S3 (`lgtm-tempo`) + `5Gi` scratch PVC | `monitoring` (`restricted`) |
| **Grafana** | Unified dashboards & Explore UI (`https://grafana.lab.nkester.com`) | Longhorn PVC (`2Gi`) | `monitoring` (`restricted`) |
| **Grafana Alloy** (`DaemonSet`) | Unified K8s API log tailer & OTLP trace receiver (`:4317/:4318`) | Stateless (pushes to Loki & Tempo) | `monitoring-agents` (`privileged`) |

## Directory Structure

```text
infrastructure/observability/
├── config/                    # Sync Wave 1 (argocd/apps/observability-config.yaml)
│   ├── namespaces.yaml        # monitoring (PSA: restricted) + monitoring-agents (PSA: privileged)
│   ├── grafana-external-secret.yaml   # ESO -> Secret/grafana-admin-credentials
│   ├── lgtm-s3-external-secret.yaml   # ESO -> Secret/lgtm-s3-credentials
│   └── kustomization.yaml
├── mimir/                     # Sync Wave 2 (argocd/apps/mimir.yaml)
│   ├── configmap.yaml         # Monolithic Mimir config (SeaweedFS S3 + 30d retention)
│   ├── statefulset.yaml       # Digest-pinned grafana/mimir:3.2.7 (non-root, readOnlyRootFilesystem)
│   ├── service.yaml           # ClusterIP :8080 (HTTP) / :9095 (gRPC)
│   └── kustomization.yaml
└── monitors/                  # Sync Wave 3 (argocd/apps/observability-monitors.yaml)
    ├── cilium-monitors.yaml   # Cilium Agent, Operator, Envoy & Hubble monitors (drops query label)
    ├── platform-monitors.yaml # Mimir, Loki, Tempo, Alloy, ArgoCD, Longhorn, SeaweedFS & cert-manager monitors
    ├── homelab-lgtm-dashboard.yaml    # Provisioned Grafana dashboard (ORSA Homelab Platform & LGTM Health)
    └── kustomization.yaml
```
