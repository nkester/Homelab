# ArgoCD Applications Directory (`/argocd/apps`)

## Purpose
This directory contains declarative Kubernetes `Application` CRD manifests managed by the root App-of-Apps controller ([root-app.yaml](/argocd/root-app.yaml)). Plane 1 bootstrap components (`Cilium 1.20.5` and `ArgoCD 10.20.6` / `v3.6.4`) remain managed exclusively in `infrastructure/bootstrap/main.tf` per [ADR-0010](/docs/adr/0010-plane-1-remote-state-and-hardware-consolidation.md).

## Execution Plan & Governance
1. **App-of-Apps Pattern Execution:** Any `Application` manifest (`kind: Application`) placed in this directory is automatically discovered and applied by `root-app.yaml`.
2. **Sync Wave Ordering:** Application manifests placed here define `argocd.argoproj.io/sync-wave` annotations to control dependency execution order:
   * **Wave -1:** System Configuration & Core API CRDs (`system-config.yaml`, `argocd-crds.yaml`, `gateway-api-crds.yaml`, `prometheus-operator-crds.yaml`).
   * **Wave 0:** Core Networking & Platform Operators (`cilium-lb-ipam.yaml`, `argo-workflows.yaml`, `gitlab-runner.yaml`, `external-secrets-operator.yaml`).
   * **Wave 1:** Storage, TLS, Serverless Operators & Service Configs (`longhorn.yaml`, `cert-manager.yaml`, `external-secrets-config.yaml`, `argo-workflows-config.yaml`, `knative-operator.yaml`, `seaweedfs-config.yaml`, `observability-config.yaml`).
   * **Wave 2:** Storage Topology, TLS Issuers, Object Storage, Core LGTM Engines & Serverless Control Plane (`longhorn-config.yaml`, `cert-manager-config.yaml`, `seaweedfs.yaml`, `knative-serving.yaml`, `mimir.yaml`, `kube-prometheus-stack.yaml`, `loki.yaml`, `tempo.yaml`).
   * **Wave 3+:** Telemetry Collectors, Monitors, Gateway Routing, Service Portal & Workload Layer (`alloy.yaml`, `observability-monitors.yaml`, `gateway-routes.yaml`, `forecastle.yaml`, CloudNativePG, RStudio, VSCode).
3. **Active Managed Applications:**
   * [`system-config.yaml`](/argocd/apps/system-config.yaml): Sync Wave `-1` — ArgoCD System Configuration (ADR-0006).
   * [`argocd-crds.yaml`](/argocd/apps/argocd-crds.yaml): Sync Wave `-1` — Vendored ArgoCD `v3.6.4` CRDs (`ServerSideApply=true`, `prune: false`; mirrored in Talos `cluster.extraManifests` for clean DR).
   * [`gateway-api-crds.yaml`](/argocd/apps/gateway-api-crds.yaml): Sync Wave `-1` — Vendored Kubernetes Gateway API `v1.6.1` Standard CRDs (ADR-0014).
   * [`prometheus-operator-crds.yaml`](/argocd/apps/prometheus-operator-crds.yaml): Sync Wave `-1` — Official Prometheus Operator CRDs (`34.0.0` / `v0.96.0`, `prune: false`, no finalizer, `Prune=false,Delete=false`; ADR-0015).
   * [`cilium-lb-ipam.yaml`](/argocd/apps/cilium-lb-ipam.yaml): Sync Wave `0` — Cilium LoadBalancer IPAM (`kourier-lb-pool` `.17`, `gateway-lb-pool` `.18`, `homelab-lb-pool` `.19–.25`) & L2 Announcements.
   * [`argo-workflows.yaml`](/argocd/apps/argo-workflows.yaml): Sync Wave `0` — Official Argo Workflows Native Helm (`2.0.21` / `v4.1.7`, `authModes: [client]`, SeaweedFS S3 artifact repo, `argo-workflow` SA, `ttlStrategy` + `podGC: OnWorkflowSuccess`).
   * [`gitlab-runner.yaml`](/argocd/apps/gitlab-runner.yaml): Sync Wave `0` — Hardened In-Cluster GitLab CI Runner (`alpine-v18.11.4`, zero-privilege `gitlab-runner-job` build-pod SA).
   * [`external-secrets-operator.yaml`](/argocd/apps/external-secrets-operator.yaml): Sync Wave `0` — External Secrets Operator (`2.15.0`, `external-secrets.io/v1`).
   * [`external-secrets-config.yaml`](/argocd/apps/external-secrets-config.yaml): Sync Wave `1` — External Secrets `ClusterSecretStore` (`v1`).
   * [`argo-workflows-config.yaml`](/argocd/apps/argo-workflows-config.yaml): Sync Wave `1` — Argo Workflows ESO S3 Credentials, `WorkflowTemplate`s, and Scoped CI Submitter RBAC.
   * [`longhorn.yaml`](/argocd/apps/longhorn.yaml): Sync Wave `1` — Longhorn Distributed Block Storage.
   * [`longhorn-config.yaml`](/argocd/apps/longhorn-config.yaml): Sync Wave `2` — Longhorn Declarative Multi-Disk Node Configuration (`longhorn.io/v1beta2` `Node` CRs).
   * [`cert-manager.yaml`](/argocd/apps/cert-manager.yaml): Sync Wave `1` — CNCF `cert-manager` TLS Lifecycle Controller (`v1.21.3`).
   * [`cert-manager-config.yaml`](/argocd/apps/cert-manager-config.yaml): Sync Wave `2` — Let's Encrypt ACME DNS-01 `ClusterIssuer`s, Cloud DNS `ExternalSecret`, and `lab.nkester.com` / `*.lab.nkester.com` Wildcard `Certificate` in `gateway-system`.
   * [`knative-operator.yaml`](/argocd/apps/knative-operator.yaml): Sync Wave `1` — Official Knative Operator Native Helm (`v1.24.0`).
   * [`seaweedfs-config.yaml`](/argocd/apps/seaweedfs-config.yaml): Sync Wave `1` — SeaweedFS Namespace & Multi-Identity ESO S3 IAM Secret (`seaweedfs_s3_config`).
   * [`observability-config.yaml`](/argocd/apps/observability-config.yaml): Sync Wave `1` — Split PSA Namespaces (`monitoring: restricted`, `monitoring-agents: privileged`) & ESO LGTM Secrets (`grafana-admin-credentials`, `lgtm-s3-credentials`).
   * [`seaweedfs.yaml`](/argocd/apps/seaweedfs.yaml): Sync Wave `2` — SeaweedFS Modular FOSS S3 Object Storage Engine (`4.57.0`, non-root hardened, ADR-0013).
   * [`knative-serving.yaml`](/argocd/apps/knative-serving.yaml): Sync Wave `2` — Knative Serving `v1.24` Runtime & Kourier Gateway (`10.10.10.17`).
   * [`mimir.yaml`](/argocd/apps/mimir.yaml): Sync Wave `2` — Custom Monolithic Grafana Mimir (`3.2.7` digest-pinned, 30d SeaweedFS S3 retention; ADR-0015).
   * [`kube-prometheus-stack.yaml`](/argocd/apps/kube-prometheus-stack.yaml): Sync Wave `2` — Official `kube-prometheus-stack` (`96.11.0`, Prometheus 48h WAL + Mimir `remoteWrite`, Grafana `13.4.1`, Alertmanager, KSM, `node-exporter`).
   * [`loki.yaml`](/argocd/apps/loki.yaml): Sync Wave `2` — Official Grafana Loki (`22.8.0` / `3.7.11`, Monolithic TSDB `v13`, 30d SeaweedFS S3 retention).
   * [`tempo.yaml`](/argocd/apps/tempo.yaml): Sync Wave `2` — Official Grafana Tempo (`3.2.2` / `3.1.2`, SingleBinary OTLP, 30d SeaweedFS S3 retention).
   * [`alloy.yaml`](/argocd/apps/alloy.yaml): Sync Wave `3` — Official Grafana Alloy (`1.17.0` / `v1.23.0`, DaemonSet in `monitoring-agents`, non-root hardened, K8s API log tailing + OTLP `:4317/:4318`).
   * [`gateway-routes.yaml`](/argocd/apps/gateway-routes.yaml): Sync Wave `3` — Cilium `Gateway/homelab-gateway` (`10.10.10.18`, `from: Same`), Centralized `HTTPRoute`s (`lab`, `argocd`, `longhorn`, `workflows`, `s3`, `grafana`), and Backend `ReferenceGrant`s (ADR-0014).
   * [`forecastle.yaml`](/argocd/apps/forecastle.yaml): Sync Wave `3` — Hardened `stakater/Forecastle` (`2.1.4` / `v2.0.3`) LAN Launchpad at `https://lab.nkester.com` (ADR-0014).
   * [`observability-monitors.yaml`](/argocd/apps/observability-monitors.yaml): Sync Wave `3` — Platform & Cilium/Hubble `ServiceMonitor`/`PodMonitor` CRs and custom **ORSA Homelab Platform & LGTM Health** Grafana dashboard.
4. **Naming Convention:** Files in this directory must match `<feature/service-name>.yaml` (e.g., `argo-workflows.yaml`, `longhorn.yaml`).
