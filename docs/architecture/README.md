# The "What" - System State 

 It describes the system as it exists right now. If you handed your laptop to another engineer, this is where they would look to understand how to interact with the lab.

# The "How" - System Intent

This is the Blueprint. It describes the logical and theoretical design of the system, often independent of the specific hardware used.

Content: High-level diagrams (Mermaid/Visio), Network Topology maps (VLAN logic), and Security Models (Zero-Trust boundaries).

Scope: The "North Star" design that guides implementation.

# Platform Architecture & Design Blueprints

## 1. Overview
This directory contains the technical specifications and blueprints for the GitOps Lab. We utilize a **4-Tier Platform Architecture** to isolate failure domains and maintain clear boundaries between physical hardware, the immutable OS, cluster management services, and analytic workloads.

## 2. Visual Model (Logical)
The following diagram illustrates the vertical integration of the platform layers and the primary traffic/dependency flows.

```mermaid
graph TD
    subgraph L4 [Layer IV: Workload Layer]
        CNPG[(CloudNativePG)]
        ORSA[ORSA Analytics Suite]
    end

    subgraph L3 [Layer III: Management Plane]
        Argo[ArgoCD GitOps]
        LH[Longhorn Storage]
        Obs[Observability Stack]
    end

    subgraph L2 [Layer II: Logical Network & Provisioning]
        Talos[Talos Linux]
        Cilium[Cilium CNI]
        VIP[Talos L2 VIP & Cilium LB-IPAM]
    end

    subgraph L1 [Layer I: Physical Infrastructure]
        ER605[ER605 Router]
        HP[HP 6300 Control Node]
        W01[HP 590 Worker 01]
        W02[Lenovo 310S Worker 02]
    end

    %% Connectivity
    ER605 --> HP
    ER605 --> W01
    ER605 --> W02
    
    Talos -.-> Cilium
    Cilium -.-> VIP
    
    Argo ==> L4
    LH -- Persistent Volumes --> L4
    Obs -- Metrics/Logs --> L2 & L3 & L4
```

## 3. Blueprint Index

| Component | Layer | Status | Document |
| :--- | :--- | :--- | :--- |
| Physical Networking | Layer I | Complete | [01-physical-network.md](./01-physical-network.md) |
| Talos Provisioning | Layer II | Complete | [02-talos-os.md](./02-talos-os.md) |
| Cilium CNI | Layer II | Complete | [03-cilium-security.md](./03-cilium-security.md) |
| GitOps & Orchestration | Layer III/IV | Complete | [04-gitops-and-orchestration.md](./04-gitops-and-orchestration.md) |
| Longhorn Storage | Layer III | Complete | [05-distributed-storage.md](./05-distributed-storage.md) |
| External Secrets | Layer III | Complete | [06-external-secrets-integration.md](./06-external-secrets-integration.md) |
| Object Storage (SeaweedFS S3) | Layer III | Complete | [07-object-storage-foundation.md](./07-object-storage-foundation.md) |
| Serverless Execution (Knative) | Layer III | Complete | [08-serverless-execution.md](./08-serverless-execution.md) |
| Ingress, TLS & Cloud DNS Edge | Layer III | Complete | [09-ingress-and-tls.md](./09-ingress-and-tls.md) |
| Observability (LGTM Stack) | Layer III | Complete | [10-observability-lgtm-stack.md](./10-observability-lgtm-stack.md) |