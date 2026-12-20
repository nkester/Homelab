# Distributed Storage Subsystem (`/infrastructure/storage`)

## Overview
This directory contains the declarative Kubernetes manifests for the cluster's distributed block storage layer (**Longhorn**) and FOSS S3 object storage layer (**SeaweedFS**, [ADR-0013](/docs/adr/0013-seaweedfs-s3-architecture.md)).

Longhorn provides resilient, replicated, persistent block storage across all three bare-metal Talos Linux desktop nodes (`controlplane-1` `10.10.10.51`, `worker-1` `10.10.10.52`, `worker-2` `10.10.10.53`).

## Architectural Design & Key Decisions
- **Helm Release Management:** Core Longhorn operator and CSI components are deployed via ArgoCD native Helm rendering in [`/argocd/apps/longhorn.yaml`](/argocd/apps/longhorn.yaml) (Sync Wave `1`, chart `v1.6.2`).
- **Declarative Multi-Disk Node Topology:** Per-node disk layouts (`longhorn.io/v1beta2` `Node` CRs) are managed declaratively in [`/infrastructure/storage/longhorn/nodes/`](/infrastructure/storage/longhorn/nodes/) and reconciled by [`/argocd/apps/longhorn-config.yaml`](/argocd/apps/longhorn-config.yaml) (Sync Wave `2`, `ServerSideApply=true`, `automated.prune: false`).
- **Secondary Dedicated HDDs:** `/var/mnt/longhorn-extra` (`1.0 TB` XFS via Talos `UserVolumeConfig`) is active on both `controlplane-1` and `worker-1` (`10 GiB` reserved, tags: `hdd`, `dedicated`).
- **`etcd` SSD Isolation:** Scheduling is explicitly disabled (`allowScheduling: false`) on `controlplane-1`'s 256 GB OS/etcd SSD (`/var/lib/longhorn`), isolating control plane quorum IOPS from block storage workloads.
- **Replica Topology:** Default volume replica count is `2` with `replicaSoftAntiAffinity: false`, enforcing strict synchronous cross-node replication across the 3-node fault domain pool.
- **Default StorageClass:** `longhorn` is configured as the default Kubernetes `StorageClass` for dynamic PVC provisioning.

## Directory Structure
```text
infrastructure/storage/
├── README.md                          # Subsystem overview (this file)
├── longhorn/
│   ├── kustomization.yaml             # Pure Kustomize bundle for Longhorn Node CRs
│   └── nodes/
│       ├── controlplane-1.yaml        # Isolates /var/lib/longhorn (etcd SSD); enables /var/mnt/longhorn-extra
│       ├── worker-1.yaml              # Enables /var/lib/longhorn + /var/mnt/longhorn-extra
│       └── worker-2.yaml              # Enables /var/lib/longhorn
└── seaweedfs/
    ├── README.md                      # SeaweedFS S3 subsystem documentation (ADR-0013)
    ├── kustomization.yaml             # Sync Wave 1 Kustomize bundle for SeaweedFS config
    └── s3-external-secret.yaml        # ExternalSecret hydrating multi-identity seaweedfs_s3_config from GitLab
```

## GitOps Deployment Path
Storage components are reconciled automatically via ArgoCD through the root App-of-Apps controller:  
- **Longhorn Operator (Helm):** [`/argocd/apps/longhorn.yaml`](/argocd/apps/longhorn.yaml) — Sync Wave `1`
- **Longhorn Node Disk Config:** [`/argocd/apps/longhorn-config.yaml`](/argocd/apps/longhorn-config.yaml) — Sync Wave `2`
- **SeaweedFS ESO Config:** [`/argocd/apps/seaweedfs-config.yaml`](/argocd/apps/seaweedfs-config.yaml) — Sync Wave `1`
- **SeaweedFS S3 Engine (Helm):** [`/argocd/apps/seaweedfs.yaml`](/argocd/apps/seaweedfs.yaml) — Sync Wave `2`

## Documentation References
For detailed architectural blueprints, failure domain calculations, and operational runbooks, refer to:  
- Block Storage Blueprint: [`/docs/architecture/05-distributed-storage.md`](/docs/architecture/05-distributed-storage.md)
- Object Storage Blueprint: [`/docs/architecture/07-object-storage-foundation.md`](/docs/architecture/07-object-storage-foundation.md)
- UI & Endpoint Access Runbook: [`/docs/runbooks/cluster-access.md`](/docs/runbooks/cluster-access.md)
