# ADR-0013: SeaweedFS Modular FOSS S3 Object Storage Architecture

* **Status:** Accepted *(Supersedes [ADR-0008](./0008-object-storage-minio.md); fulfills [ADR-0011](./0011-minio-foss-deprecation-and-s3-migration-strategy.md) Phase 2)*
* **Date:** 2026-12-03
* **Author:** Neil Kester

## 1. Context
In [ADR-0011](./0011-minio-foss-deprecation-and-s3-migration-strategy.md), MinIO's upstream transition to a source-only community model and removal/privatization of public container images (`quay.io/minio/minio` `401`, `docker.io/minio/minio` `404`) forced a temporary pin to community image `pgsty/minio:RELEASE.2026-08-04T00-00-00Z` and scheduled a full migration to an unencumbered FOSS S3 backend in **Feature 4.3**.

Audit-Before-Write (ABW) during Feature 4.3 initiation also exposed two critical platform realities:
1. **Dual MinIO Footprint:** Beyond `minio-operator` and `minio-tenant`, `infrastructure/bootstrap/argo-workflows/kustomization.yaml` imported upstream `quick-start-minimal.yaml` (`v3.5.4`), which deployed a second unpersisted sandbox `Deployment/minio`, `Service/minio:9000`, and hardcoded plaintext `Secret/my-minio-cred` (`admin`/`password`) inside `argo-workflows`.
2. **Rotational SATA HDD & Multi-Epic Workload Profile:** The 3-node bare-metal cluster (`controlplane-1`, `worker-1`, `worker-2`) runs Longhorn 2-replica synchronous block storage over rotational SATA HDDs (`~100–150` random IOPS per spindle). Downstream consumers include **Feature 5.1 (LGTM Stack — Loki/Tempo/Mimir high-frequency small chunks)**, **Feature 5.3 (Velero DR)**, **Feature 6.1 (CloudNativePG `barman-cloud` WAL archiving)**, and **Features 6.2–6.3 (RStudio, VSCode, KubeFlow)**.

We evaluated **SeaweedFS (`Apache-2.0`)** against **Garage `v2.6.0` (`AGPL-3.0`)**.

## 2. Decision

1. **Core S3 Engine — SeaweedFS (`Apache-2.0`) via Official Native ArgoCD Helm (`4.56.0` / `appVersion: 4.56`):**
   * Deploy SeaweedFS using the official Helm repository (`https://seaweedfs.github.io/seaweedfs/helm`) and OSS image (`chrislusf/seaweedfs`) in modular mode (`1 master`, `2 volume` with cross-node `podAntiAffinity`, `1 filer` with embedded LevelDB2 metadata PVC, and `1` standalone stateless `s3` gateway on `8333/TCP` with Prometheus `metricsPort: 9327`).
   * **Zero Double-Replication Write Amplification:** Pin `global.enableReplication: false`, `global.replicationPlacement: "000"`, `master.defaultReplication: "000"`, and `filer.defaultReplicaPlacement: "000"`. Block-level redundancy is delegated exclusively to Longhorn (`numberOfReplicas: 2`, `replicaSoftAntiAffinity: false`) across our 3-node fault domain pool, while SeaweedFS Haystack append-only volume packing converts small-object writes into sequential HDD I/O.
   * **Why Garage Was Rejected:** Official `deuxfleurs/garage` Helm pods boot in `NO ROLE ASSIGNED` state requiring imperative `garage layout assign/apply` steps (conflicting with zero-touch `root-app.yaml` GitOps DR unless adding a single-maintainer community operator), stores objects as hashed POSIX files on HDDs, and omits S3 bucket versioning and Object Lock.

2. **Decoupled 2-App GitOps Pattern & Multi-Identity ESO IAM (`Zero-Token-in-Git`):**
   * **`argocd/apps/seaweedfs-config.yaml` (Sync Wave `1`):** Creates namespace `seaweedfs` and hydrates `Secret/seaweedfs-s3-secret` (key `seaweedfs_s3_config`) via External Secrets Operator from Masked GitLab CI/CD Variables (`S3_ADMIN_ACCESS_KEY`/`S3_ADMIN_SECRET_KEY` and `S3_ARGO_ACCESS_KEY`/`S3_ARGO_SECRET_KEY`).
   * **`argocd/apps/seaweedfs.yaml` (Sync Wave `2`):** Mounts `existingConfigSecret: "seaweedfs-s3-secret"` with `s3.enableAuth: true` and provisions baseline buckets (`test-bucket`, `velero-backups`, `argo-artifacts`). `argo-workflows` is restricted strictly to `Read:argo-artifacts`, `Write:argo-artifacts`, and `List:argo-artifacts`.
   * **Explicit Local S3 Region Standard:** Standardize on `region: homelab-local` across all internal S3 clients to eliminate ambiguity with external AWS regions while satisfying AWS SigV4 signing scope requirements.

3. **Zero-Trust Network Boundary (`https://s3.lab.nkester.com` SigV4-Only Ingress):**
   * Expose *only* the AWS SigV4-authenticated stateless `seaweedfs-s3:8333` gateway over Let's Encrypt wildcard TLS (`https://s3.lab.nkester.com`, `10.10.10.18`, `proxy-body-size: "0"`, `proxy-request-buffering: "off"`, `proxy-buffering: "off"`).
   * Isolate unauthenticated SeaweedFS Master (`:9333`) and Filer (`:8888`) admin UIs strictly to `ClusterIP` (`kubectl port-forward` only).

4. **`argo-workflows` MinIO Purge Bridge (Deferred Full Helm Migration to Feature 4.4):**
   * Strip `Deployment/minio`, `Service/minio`, and `Secret/my-minio-cred` from `quick-start-minimal.yaml` via Kustomize `$patch: delete` overlays, remove the `pgsty/minio` image override, hydrate `Secret/argo-workflows-s3-creds` via ESO, and strategic-merge patch both `ConfigMap/artifact-repositories` and `ConfigMap/workflow-controller-configmap` to `seaweedfs-s3.seaweedfs.svc.cluster.local:8333` (`bucket: argo-artifacts`, `region: homelab-local`). Full migration off `quick-start-minimal.yaml` to native Helm is scheduled for Feature 4.4.

## 3. Consequences

* **Positive:**
  * Eliminates 100% of deprecated MinIO (`pgsty/minio` and `quay.io/minio/operator`) containers across all namespaces, fulfilling [ADR-0011](./0011-minio-foss-deprecation-and-s3-migration-strategy.md).
  * Upgrades S3 authentication from shared root credentials to per-workload bucket-scoped IAM policies (`seaweedfs_s3_config`).
  * Haystack volume packing and `replication: "000"` optimize rotational SATA HDD IOPS for Epic 5.1 (LGTM) and Epic 6 (CNPG/ORSA/KubeFlow).
  * Reclaims `200Gi` logical (`400Gi` replicated) of Longhorn capacity previously held by `minio-tenant` (detached PVCs retained intentionally by Kubernetes `StatefulSet` safety defaults for verified Longhorn UI reclamation).
* **Negative / Operational Guardrails:**
  * **Epic 5.2 (`CiliumNetworkPolicy`):** Default-deny policies must allow SeaweedFS internal HTTP + gRPC (`+10000`) ports (`9333`/`19333`, `8080`/`18080`, `8888`/`18888`, `8333`, and `9327` metrics).
  * **Epic 6.1 (`CloudNativePG` `barman-cloud`):** Newer AWS SDK v2 / Boto3 clients may require `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` and `AWS_RESPONSE_CHECKSUM_VALIDATION=when_required` when uploading chunked WAL archives to non-AWS S3 endpoints.
  * **Feature 4.4 (`Cilium Gateway API`):** `s3.lab.nkester.com` joins `argocd`, `longhorn`, and `workflows` in the Feature 4.4 `HTTPRoute` migration inventory.
