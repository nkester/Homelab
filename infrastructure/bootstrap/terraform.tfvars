# ==============================================================================
# Feature 3.4-R: Iterative Node Provisioning Configuration (terraform.tfvars)
# ==============================================================================

cluster_name          = "homelab-cluster"
talos_version         = "v1.13.7"
talos_upgrade_version = "v1.14.6"
kubernetes_version    = "1.36.1"
cluster_vip           = "10.10.10.10"
gateway_ip            = "10.10.10.1"
node_subnet           = "10.10.10.0/24"

# ------------------------------------------------------------------------------
# Step 3.1: Control Plane Node (HP Compaq Pro 6300 SFF - 20GB RAM)
# Primary OS/etcd Disk: /dev/sda (256GB SSD)
# Secondary Data Disk:  /dev/sdb (931.5GB 2.5" HDD mounted at /var/mnt/longhorn-extra)
# ------------------------------------------------------------------------------
control_plane = {
  hostname             = "controlplane-1"
  ip                   = "10.10.10.51"
  interface            = "eno1"
  install_disk         = "/dev/sda"
  allow_scheduling     = true
  mount_secondary_disk = true
}

# ------------------------------------------------------------------------------
# Steps 3.2 & 3.3: Worker Nodes (Iterative Provisioning)
# - For Step 3.1 (Control Plane only): leave worker_nodes = {} empty.
# - For Step 3.2 (Worker 1 - HP Pavilion 590-p0xxx): uncomment "worker-1".
# - For Step 3.3 (Worker 2 - Lenovo ideacenter 310S): uncomment "worker-2".
# ------------------------------------------------------------------------------
worker_nodes = {
  # Step 3.2: Worker 1 (HP Pavilion 590-p0xxx - 12GB RAM, Dual 1TB HDDs)
  # Primary OS Disk:     /dev/sdc (1.0TB ST1000DM003-1SB1)
  # Secondary Data Disk: /dev/sdd (1.0TB WDC WD10EZEX-60W mounted at /var/mnt/longhorn-extra)
  "worker-1" = {
    ip                   = "10.10.10.52"
    interface            = "enp2s0"
    install_disk         = "/dev/sdc"
    mount_secondary_disk = true
  }

  # Step 3.3: Worker 2 (Lenovo ideacenter 310S - 8GB RAM, 500GB HDD)
  # Primary OS Disk: /dev/sdc (465.8GB ST500DM002-1SB10)
  "worker-2" = {
    ip                   = "10.10.10.53"
    interface            = "enp2s0"
    install_disk         = "/dev/sdc"
    mount_secondary_disk = false
  }
}

# ------------------------------------------------------------------------------
# Phase 4: Declarative ArgoCD & App-of-Apps Bootstrap
# Keep false during Phase 3 node staging; set to true in Phase 4 once all 3 nodes
# are running in their final enclave positions on the TL-SG108E switch.
# ------------------------------------------------------------------------------
enable_argocd_bootstrap = true
