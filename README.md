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

## Setup

```bash
# Bootstrap the edge cluster with Lattice
lattice install -f install-values.yaml

# Flux + flux-bootstrap LatticePackages are distributed to every cluster.
# flux-bootstrap uses ${cluster.name} to point each cluster's Flux at
# its own directory in this repo. No manual per-cluster bootstrap needed.
#
# One-time: apply the edge cluster's initial Flux bootstrap
# (after this, Flux manages itself from git)
kubectl apply -k clusters/edge/
```

After that, everything is git-driven:
- Edge Flux reads `clusters/edge/` → provisions backend via LatticeCluster
- Lattice distributes Flux + flux-bootstrap to backend
- Backend Flux reads `clusters/backend/` → deploys media services

## Structure

```
charts/
└── flux-bootstrap/       Helm chart: GitRepository + Kustomization per cluster

base/
└── packages/
    ├── flux.yaml          LatticePackage: Flux
    └── flux-bootstrap.yaml LatticePackage: per-cluster Flux → git binding

clusters/
├── edge/                  Edge cluster (parent)
│   ├── backend-cluster.yaml  LatticeCluster: provisions backend
│   └── edge-services/        HAProxy + route-adapter
└── backend/               Backend cluster (child)
    └── media/                Jellyfin, Sonarr, NZBGet
```

## Publishing the bootstrap chart

The `flux-bootstrap` chart must be published to an OCI registry:

```bash
helm package charts/flux-bootstrap
helm push flux-bootstrap-0.1.0.tgz oci://ghcr.io/evan-hines-js/charts
```

## Adding a service

Create a YAML in `clusters/backend/media/`, add it to the kustomization,
commit, push. Flux picks it up within 10 minutes.

## Adding a cluster

Create a `clusters/{name}/` directory with a kustomization, add a
LatticeCluster in the parent's directory. Lattice provisions it,
distributes Flux + flux-bootstrap, the new cluster's Flux reads
`clusters/{name}/` from git automatically.
