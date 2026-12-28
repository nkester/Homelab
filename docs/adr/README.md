# Purpose: Architectural Decision Records (The "Why") - System History

This is the Black Box Recorder. ADR stands for Architectural Decision Record. It captures the "Why" behind a specific change, specifically focusing on the trade-offs made at a point in time.

Content: Short, immutable documents that follow a specific pattern (Context, Decision, Consequences).

Scope: Historical records of pivot points.

## ADR Index

| ADR | Title | Status | Date |
| :--- | :--- | :--- | :--- |
| [ADR-0001](./0001-subnet-pivot.md) | Subnet Pivot to 192.168.1.x | Superseded by ADR-0002 | 2026-04-17 |
| [ADR-0002](./0002-orbi-12-bridge-for-cluster-backhaul.md) | Orbi L2 Bridge for Cluster Backhaul | Accepted | 2026-04-29 |
| [ADR-0003](./0003-talos-native-vip-layer2.md) | Talos Native Layer 2 Virtual IP | Accepted | 2026-07-26 |
| [ADR-0004](./0004-cni-and-datapath.md) | Cilium eBPF CNI & Native Routing | Accepted | 2026-07-30 |
| [ADR-0005](./0005-in-cluster-gitlab-runner.md) | In-Cluster GitLab Runner for Private Enclave Orchestration | Accepted | 2026-08-11 |
| [ADR-0006](./0006-exclude-cilium-identities-from-argocd-pruning.md) | Exclude Cilium eBPF Identities from ArgoCD Resource Pruning | Accepted | 2026-08-13 |
| [ADR-0007](./0007-external-secrets-provider.md) | External Secrets Provider (GitLab CI/CD Variables) | Accepted | 2026-08-17 |
| [ADR-0008](./0008-object-storage-minio.md) | Object Storage Foundation (MinIO Operator & Tenant) | Superseded by ADR-0013 | 2026-08-18 |
| [ADR-0009](./0009-serverless-knative-ingress.md) | Serverless Execution & Ingress Strategy (Knative + Kourier vs NGINX) | Accepted (Amended by ADR-0012) | 2026-08-25 |
| [ADR-0010](./0010-plane-1-remote-state-and-hardware-consolidation.md) | Plane 1 Remote State and Hardware Consolidation | Accepted | 2026-11-15 |
| [ADR-0011](./0011-minio-foss-deprecation-and-s3-migration-strategy.md) | MinIO FOSS Deprecation and Strategic S3 Migration Path | Accepted (Fulfilled by ADR-0013) | 2026-11-15 |
| [ADR-0012](./0012-ingress-tls-and-nginx-retirement.md) | Hybrid Cloud DNS-01 Wildcard TLS Strategy & Ingress NGINX Retirement Plan | Accepted (Fulfilled by ADR-0014) | 2026-11-29 |
| [ADR-0013](./0013-seaweedfs-s3-architecture.md) | SeaweedFS Modular FOSS S3 Object Storage Architecture | Accepted | 2026-12-03 |
| [ADR-0014](./0014-cilium-gateway-api-wireguard-and-forecastle-portal.md) | Cilium Gateway API Cutover, WireGuard East-West Encryption & Forecastle Launchpad | Accepted | 2026-12-09 |
| [ADR-0015](./0015-lgtm-observability-architecture.md) | LGTM Observability Stack Architecture (Mimir, Loki, Tempo, Grafana, Prometheus & Alloy) | Accepted | 2026-12-27 |
