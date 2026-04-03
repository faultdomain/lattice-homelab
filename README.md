# Lattice Homelab

GitOps-managed homelab powered by [Lattice](https://github.com/evan-hines-js/lattice),
a Kubernetes operator for multi-cluster lifecycle management. Lattice handles
cluster provisioning, service mesh, secrets, and security policies — this repo
defines what runs where.

Two Proxmox clusters: an edge DMZ running HAProxy, and a backend running the
media stack (Jellyfin, Sonarr, NZBGet + WireGuard VPN). Flux watches this repo
and reconciles all state automatically.

## Architecture

```
Edge Cluster (parent)                Backend Cluster (child)
├── HAProxy firewall                 ├── Jellyfin
├── route-adapter sidecar            ├── Sonarr → NZBGet → WireGuard VPN
└── provisions backend ──────────────└── self-managing after pivot
```

Routes are discovered automatically via heartbeats. HAProxy routes by
Host header to the backend's Istio ingress gateway.

## Prerequisites

See [examples/homelab](https://github.com/evan-hines-js/lattice/tree/main/examples/homelab)
in the Lattice repo for Proxmox setup, InfraProvider configuration, network
layout, and IP allocation.

## Setup

```bash
# Publish the flux-bootstrap chart (one time)
helm package charts/flux-bootstrap
helm push flux-bootstrap-0.1.0.tgz oci://ghcr.io/evan-hines-js/charts

# Bootstrap the edge cluster — installs Lattice + Flux + flux-bootstrap
lattice install -f clusters/edge/cluster.yaml
```

That's it. The config file contains the LatticeCluster + LatticePackages.
After install, the package controller installs Flux, flux-bootstrap connects
Flux to this repo at `clusters/edge/`, and everything is self-managing.

That's it. Everything after is git-driven:
- Edge Flux reads `clusters/edge/` → self-manages edge + provisions backend
- Lattice distributes Flux + flux-bootstrap LatticePackages to backend
- Backend Flux reads `clusters/backend/` → deploys media services

No manual per-cluster bootstrap needed — `flux-bootstrap` LatticePackage
uses `${cluster.name}` to point each cluster's Flux at its own directory.

## Structure

```
charts/
└── flux-bootstrap/          Helm chart: GitRepository + Kustomization per cluster

base/
└── packages/
    ├── flux.yaml            LatticePackage: Flux on every cluster
    └── flux-bootstrap.yaml  LatticePackage: per-cluster Flux → git binding

clusters/
├── edge/                    Edge cluster (parent)
│   ├── cluster.yaml            LatticeCluster definition (used by lattice install)
│   ├── backend-cluster.yaml    LatticeCluster: provisions backend
│   └── edge-services/          HAProxy + route-adapter
└── backend/                 Backend cluster (child)
    └── media/                  Jellyfin, Sonarr, NZBGet
```

## Adding a service

Create a YAML in `clusters/backend/media/`, add it to the kustomization,
commit, push. Flux picks it up within 10 minutes.

## Adding a cluster

Create a `clusters/{name}/` directory with a kustomization, add a
LatticeCluster in the parent's directory. Lattice provisions it,
distributes Flux + flux-bootstrap, the new cluster's Flux reads
`clusters/{name}/` from git automatically.
