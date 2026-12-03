# SeaweedFS S3 Object Storage Configuration (`/infrastructure/storage/seaweedfs`)

## Overview
This directory contains the declarative ESO secret and Kustomize configuration for **SeaweedFS (`4.56.0`, Apache-2.0)**, the cluster's FOSS S3-compatible object storage layer ([ADR-0013](../../../docs/adr/0013-seaweedfs-s3-architecture.md)).

## Components
* **`kustomization.yaml`**: Pure Kustomize bundle reconciled by [`argocd/apps/seaweedfs-config.yaml`](../../../argocd/apps/seaweedfs-config.yaml) in Sync Wave `1`.
* **`s3-external-secret.yaml`**: `ExternalSecret` hydrating `Secret/seaweedfs-s3-secret` (key `seaweedfs_s3_config`) from Masked GitLab CI/CD Variables (`S3_ADMIN_ACCESS_KEY`, `S3_ADMIN_SECRET_KEY`, `S3_ARGO_ACCESS_KEY`, `S3_ARGO_SECRET_KEY`) with multi-identity IAM scoping (`admin` global + `argo-workflows` scoped to `argo-artifacts`).

## Core Endpoints & Operations
* **In-Cluster S3 API:** `http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333` (`region: homelab-local`)
* **North-South HTTPS S3 API (SigV4 Auth):** `https://s3.lab.nkester.com` (Cilium VIP `10.10.10.18` via `ingress-routes`)
* **Admin UIs (`ClusterIP` - Only — No Native Auth):**
  * Master UI: `svc/seaweedfs-master:9333` (`kubectl -n seaweedfs port-forward svc/seaweedfs-master 9333:9333`)
  * Filer UI: `svc/seaweedfs-filer:8888` (`kubectl -n seaweedfs port-forward svc/seaweedfs-filer 8888:8888`)
* **Provisioned Buckets:** `test-bucket`, `velero-backups`, `argo-artifacts`
* **Architecture Blueprint:** [07-object-storage-foundation.md](../../../docs/architecture/07-object-storage-foundation.md)
