# Epic 5: Observability & Security Posture - Engineering Log

## Overview
Deployment of full-stack FOSS observability (LGTM + Prometheus + Alloy), Zero-Trust East-West network micro-segmentation (`CiliumNetworkPolicy`), automated cluster disaster recovery (Velero → SeaweedFS S3 + GCP GCS), internal PKI/mTLS (`cert-manager` Private CA & `trust-manager`), and Gateway API authentication (`ExternalAuth`).

---

## Feature 5.1: LGTM Stack Deployment (Loki, Grafana, Tempo, Mimir, Prometheus & Alloy)

### Key Technical Decisions & Milestones

* **Pre-Execution Dual-Model Security Screening & Architecture Lock:**
  * Locked Decisions 1–4 (**Option A / A / A / A**) in `docs/implementation plans/feature_5-1_implementation_plan.md` and completed dual-model `/security-screening` (Claude Opus + Gemini Carbon) reducing residual pre-execution risk to `0 CRITICAL / 0 HIGH / 0 MEDIUM`.
  * Tracked East-West LGTM `CiliumNetworkPolicy` allowlists (Row 8) and `ClusterSecretStore/gitlab-secret-store` namespace `spec.conditions` allowlist (Row 11) directly into **Feature 5.2** on `docs/HomeLab_Project_Roadmap.csv`.

* **Plane 1 Control-Plane Metrics Exposure & Talos Host Firewall (`infrastructure/bootstrap/main.tf`):**
  * Saved an off-repo `etcd` snapshot (`/home/neil/homelab-backups/etcd-pre-5-1.snapshot`, `chmod 600`) and added `*.snapshot`/`*.db` to `.gitignore` prior to applying `tofu plan` (`0 destroyed`, zero `image` diff).
  * Bound `kube-controller-manager` (`:10257`) and `kube-scheduler` (`:10259`) to `0.0.0.0` (preserving verified `localhost` liveness probes) and `etcd` `listen-metrics-urls` to `http://127.0.0.1:2381,http://10.10.10.51:2381`, followed by a clean `controlplane-1` reboot (`talosctl reboot`) after verifying all 9 Longhorn volumes `attached / healthy`.
  * Deployed multi-node Talos `NetworkRuleConfig` (`nftables`) ingress allowlists (`10.10.10.51–53/32`, `10.244.0.0/16`) gating `2381, 10257, 10259, 9100, 9962–9965` on `controlplane-1` and `9100, 9962–9965` on workers; empirically verified external VLAN 1 `curl` to `10.10.10.51:2381` timed out (`exit 28`).
  * Enabled Cilium/Envoy/Operator and ArgoCD metrics ports in `main.tf` (`serviceMonitor.enabled: false` to keep Plane 2 monitor ownership clean).

* **SeaweedFS S3 Isolation, Decoupled CRDs & Split PSA Namespaces:**
  * Provisioned dedicated S3 buckets (`lgtm-loki`, `lgtm-tempo`, `lgtm-mimir`) and bucket-scoped ESO IAM identity `lgtm-observability` in `seaweedfs`.
  * Deployed `prometheus-operator-crds` (`34.0.0`, Sync Wave `-1`, `prune: false`, no finalizer, `Prune=false,Delete=false` verified on CRDs).
  * Split `Namespace/monitoring` (`enforce: restricted`) from `Namespace/monitoring-agents` (`enforce: privileged`), hydrating `grafana-admin-credentials` and `lgtm-s3-credentials` via ESO.

* **Core LGTM Stack, Monitors & North-South HTTPS Gateway:**
  * Deployed digest-pinned Monolithic **Mimir** (`3.2.7@sha256:6d2550b3...`, `workingDir: /data`, separate S3 `storage_prefix` values for `blocks`/`ruler`/`alertmanager`, `max_global_series_per_user: 500000`), **`kube-prometheus-stack`** (`96.11.0`, `arbitraryFSAccessThroughSMs.deny: true`, `enforcedSampleLimit: 120000`, `grafana.rbac.namespaced: true`, KSM omitting `secrets`/`configmaps`), **Loki** (`22.8.0` / `3.7.11`, TSDB `v13`), **Tempo** (`3.2.2` / `3.1.2`, `SingleBinary`), and **Grafana Alloy** (`1.17.0` / `v1.23.0`, `loki.source.kubernetes` with zero `hostPath`, zero `secrets` RBAC, dropping `gitlab-runner` and non-`Running` pod phases).
  * Disabled `prometheus-node-exporter.kubeRBACProxy` due to `bearerTokenFile` incompatibility with `arbitraryFSAccessThroughSMs.deny: true` (port `9100` remains gated at `nftables` by Talos `NetworkRuleConfig`).
  * Published `https://grafana.lab.nkester.com` via `gateway-routes` (`HTTPRoute` + `ReferenceGrant/allow-gateway-to-grafana`, `Referrer-Policy: no-referrer`) and provisioned the **ORSA Homelab Platform & LGTM Health** dashboard (`observability-monitors`).

* **Empirical Validation & Cleanup (DoD #1 & DoD #2):**
  * Executed temporary Sync Wave `4` `Job/lgtm-telemetry-smoke` verifying end-to-end OTLP trace push → Tempo query (`TEMPO_TRACE_VERIFIED_OK`), Alloy pod log tail → Loki query (`LOKI_LOG_VERIFIED_OK`), and Prometheus `remote_write` → Mimir query (`MIMIR_QUERY`), then declaratively pruned `lgtm-smoke-test` via Git (`namespace/lgtm-smoke-test` confirmed `NotFound`).
  * Verified **`53 UP / 0 DOWN`** scrape targets in Grafana, steady-state clean logs across Mimir/Prometheus/Alloy, and zero cluster-wide `secrets` RBAC on Grafana and Alloy.
  * Authored [ADR-0015](../adr/0015-lgtm-observability-architecture.md), [10-observability-lgtm-stack.md](../architecture/10-observability-lgtm-stack.md), and [infrastructure/observability/README.md](../../infrastructure/observability/README.md).
