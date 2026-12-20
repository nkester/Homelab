# 08 - Serverless Execution (Knative)

## 1. Abstract
* **Purpose:** Provides an enterprise-grade, scale-to-zero Function-as-a-Service (FaaS) compute layer powered by **Knative Serving**, mirroring AWS Lambda for event-driven analytic workloads and microservices.
* **Platform Tier:** Layer III (Management & Serverless Control Plane) & Layer IV (Event-Driven Analytic Compute)
* **Owner:** Platform Engineering & ORSA Systems Architect

---

## 2. Component Architecture

The serverless execution plane consists of four coordinated components reconciled declaratively via ArgoCD (`argocd/root-app.yaml` tracking `argocd-deploy`):

1. **Knative Operator (Wave 1 — `knative-operator`):**
   Deployed via official native ArgoCD Helm (`https://knative.github.io/operator`, chart `v1.24.0`, `ServerSideApply=true`, `ServerSideDiff=true`), managing CRDs and lifecycle reconciliation for `KnativeServing` with native `discovery.k8s.io/v1` `EndpointSlice` support (zero `v1 Endpoints` deprecation warnings on Kubernetes `v1.36.1`).
2. **Knative Serving Control Plane (Wave 2 — `knative-serving`):**
   Reconciled via `KnativeServing` CR (`infrastructure/serverless/knative/serving/knative-serving-cr.yaml`, `spec.version: "1.24"`):
   * **Autoscaler (KPA):** Monitors request concurrency and scales revisions dynamically, including down to `0` replicas after idle retention windows.
   * **Activator:** Intercepts traffic destined for scaled-to-zero revisions, buffers the HTTP request, signals the Autoscaler to instantiate a pod (cold start), and proxies the request once `2/2 Running`.
   * **Controller & Webhooks:** Reconcile `Service`, `Configuration`, `Revision`, `Route`, `PodAutoscaler`, and `ServerlessService` CRDs.
3. **Kourier Ingress Gateway (Layer II/III — `knative-serving`):**
   Lightweight Envoy-based gateway dedicated exclusively to Knative traffic (per [ADR-0009](../adr/0009-serverless-knative-ingress.md)). Deterministically pinned to VIP **`10.10.10.17`** via `CiliumLoadBalancerIPPool/kourier-lb-pool` and ARP-announced via `CiliumL2AnnouncementPolicy` (isolated from Cilium Gateway API on `10.10.10.18` and unallocated shared VIPs `10.10.10.19–10.10.10.25`).
4. **Event-Driven Workflow Trigger Bridge (`argo-workflows`):**
   `WorkflowTemplate/knative-event-trigger` (`infrastructure/bootstrap/argo-workflows/knative-trigger-workflow-template.yaml`) bridges **Argo Workflows** (`v4.1.7` via native Helm `2.0.21`, with controller-wide `ttlStrategy` + `podGC: OnWorkflowSuccess`) to **Knative Serving** over WireGuard-encrypted cluster-internal DNS.

---

## 3. Routing & Trigger Architecture

```mermaid
flowchart LR
    subgraph External["VLAN 1 / VLAN 10 Clients"]
        Client["Workstation / Mobile HTTP<br/>http://&lt;svc&gt;-&lt;ns&gt;.fn.lab.nkester.com"]
    end

    subgraph InCluster["In-Cluster Event Triggers (argo-workflows)"]
        ArgoWF["Argo WorkflowTemplate<br/>knative-event-trigger"]
    end

    subgraph Serverless["Knative Serving (knative-serving)"]
        Kourier["Kourier Envoy Gateway<br/>VIP: 10.10.10.17 (kourier-lb-pool)"]
        Activator["Knative Activator &amp; Autoscaler"]
        Ksvc["Knative Service Pod (default)<br/>helloworld-go (0 ↔ N replicas)"]
    end

    Client -->|"HTTP :80 -> 10.10.10.17"| Kourier
    Kourier --> Activator
    ArgoWF -->|"CoreDNS: http://helloworld-go.default.svc.cluster.local"| Activator
    Activator -->|"Cold Start (~900ms–1s)"| Ksvc
```

* **External Enclave Routing (`fn.lab.nkester.com`):** Configured via `spec.config.domain` (`fn.lab.nkester.com: ""`) and `domain-template: "{{.Name}}-{{.Namespace}}.{{.Domain}}"`, paired with Google Cloud DNS wildcard `A` record `*.fn.lab.nkester.com -> 10.10.10.17` ([ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md)). Automated Knative TLS (`net-certmanager`) is scheduled alongside the Knative Operator upgrade in Feature 4.4.
* **In-Cluster Event-Driven Routing (`svc.cluster.local`):** Internal orchestrators (Argo Workflows DAGs, GitLab Runner jobs) invoke `http://<service>.<namespace>.svc.cluster.local` directly over CoreDNS without external DNS or gateway hops.

---

## 4. Operational Guardrails & Resource Posture

* **Cluster Capacity (Post-Feature 3.4-R):** Following the all-desktop hardware consolidation ([ADR-0010](../adr/0010-plane-1-remote-state-and-hardware-consolidation.md)), the cluster operates with **40 GB total RAM** (`controlplane-1`: 20 GB, `worker-1`: 12 GB, `worker-2`: 8 GB) on **1000BASE-T Gigabit Ethernet**. Knative Serving control plane pods distribute cleanly across all three nodes without memory starvation.
* **Deterministic KPA Binding & Container Hardening:** All Knative `Service` manifests explicitly declare `autoscaling.knative.dev/class: "kpa.autoscaling.knative.dev"` to prevent bootstrap webhook race conditions, alongside hardened `securityContext` defaults (`runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`).
* **Non-Overlapping LB-IPAM:** `CiliumLoadBalancerIPPool/homelab-lb-pool` is bounded explicitly to `10.10.10.17–10.10.10.25`, preventing ARP/IP collisions with the ER605 VLAN 10 DHCP pool (`10.10.10.30–10.10.10.99`).
