# ArgoCD Applications Directory (`/argocd/apps`)

## Purpose
This directory contains declarative Kubernetes `Application` CRD manifests managed by the root App-of-Apps controller ([root-app.yaml](/argocd/root-app.yaml)).

## Execution Plan & Governance
1. **App-of-Apps Pattern Execution:** Any `Application` manifest (`kind: Application`) placed in this directory is automatically discovered and applied by `root-app.yaml`.  
2. **Sync Wave Ordering:** Application manifests placed here define `argocd.argoproj.io/sync-wave` annotations to control dependency execution order:  
   * **Wave -1:** System Configuration (`system-config.yaml` - CiliumIdentity exclusion rules).
   * **Wave 0:** Core Networking & Platform Operators (`cilium-lb-ipam.yaml`, `argo-workflows.yaml`, `gitlab-runner.yaml`, `external-secrets-operator.yaml`).
   * **Wave 1:** Storage, Ingress, TLS & Runtime Operators (`longhorn.yaml`, `ingress-nginx.yaml`, `cert-manager.yaml`, `external-secrets-config.yaml`, `knative-operator.yaml`, `seaweedfs-config.yaml`).
   * **Wave 2:** Storage Topology, TLS Issuers, Object Storage & Serverless Control Plane (`longhorn-config.yaml`, `cert-manager-config.yaml`, `seaweedfs.yaml`, `knative-serving.yaml`).
   * **Wave 3+:** Ingress Routing & Workload Layer (`ingress-routes.yaml`, CloudNativePG, RStudio, VSCode).  
3. **Active Managed Applications:**
   * [`system-config.yaml`](/argocd/apps/system-config.yaml): Sync Wave `-1` - ArgoCD System Configuration (ADR-0006).
   * [`cilium-lb-ipam.yaml`](/argocd/apps/cilium-lb-ipam.yaml): Sync Wave `0` - Cilium LoadBalancer IPAM & L2 Announcement.
   * [`argo-workflows.yaml`](/argocd/apps/argo-workflows.yaml): Sync Wave `0` - Argo Workflows Engine.
   * [`gitlab-runner.yaml`](/argocd/apps/gitlab-runner.yaml): Sync Wave `0` - In-cluster GitLab CI Runner Agent.
   * [`external-secrets-operator.yaml`](/argocd/apps/external-secrets-operator.yaml): Sync Wave `0` - External Secrets Operator.
   * [`external-secrets-config.yaml`](/argocd/apps/external-secrets-config.yaml): Sync Wave `1` - External Secrets Cluster Stores.
   * [`longhorn.yaml`](/argocd/apps/longhorn.yaml): Sync Wave `1` - Longhorn Distributed Block Storage.
   * [`longhorn-config.yaml`](/argocd/apps/longhorn-config.yaml): Sync Wave `2` - Longhorn Declarative Multi-Disk Node Configuration (`longhorn.io/v1beta2` `Node` CRs).
   * [`ingress-nginx.yaml`](/argocd/apps/ingress-nginx.yaml): Sync Wave `1` - Ingress NGINX Controller (Default Wildcard TLS; migrating to Cilium Gateway API in Feature 4.4 per ADR-0012).
   * [`cert-manager.yaml`](/argocd/apps/cert-manager.yaml): Sync Wave `1` - CNCF cert-manager TLS Lifecycle Controller (`v1.21.3`).
   * [`cert-manager-config.yaml`](/argocd/apps/cert-manager-config.yaml): Sync Wave `2` - Let's Encrypt ACME DNS-01 `ClusterIssuer`s, Cloud DNS `ExternalSecret`, and `*.lab.nkester.com` Wildcard `Certificate`.
   * [`ingress-routes.yaml`](/argocd/apps/ingress-routes.yaml): Sync Wave `3` - Production HTTPS `Ingress` Routes (`argocd`, `longhorn`, `workflows`, `s3`).
   * [`knative-operator.yaml`](/argocd/apps/knative-operator.yaml): Sync Wave `1` - Knative Serving Operator.
   * [`seaweedfs-config.yaml`](/argocd/apps/seaweedfs-config.yaml): Sync Wave `1` - SeaweedFS Namespace & Multi-Identity ESO S3 IAM Secret (`seaweedfs_s3_config`).
   * [`seaweedfs.yaml`](/argocd/apps/seaweedfs.yaml): Sync Wave `2` - SeaweedFS Modular FOSS S3 Object Storage Engine (`4.56.0`, ADR-0013).
   * [`knative-serving.yaml`](/argocd/apps/knative-serving.yaml): Sync Wave `2` - Knative Serving Runtime & Kourier Gateway.
4. **Naming Convention:** Files in this directory must match `<feature/service-name>.yaml` (e.g., `argo-workflows.yaml`, `longhorn.yaml`).
