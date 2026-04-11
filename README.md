# Lattice Homelab

A complete, self-managing homelab running on [Lattice](https://github.com/faultdomain/lattice). One command provisions two Kubernetes clusters on Proxmox, deploys a media stack behind a firewall, sets up DNS, mesh networking, and GitOps — then gets out of the way.

```
lattice install -f clusters/edge/cluster.yaml
```

That's it. Everything else is git-driven.

## What you get

```
Internet
  │
  ▼
Edge Cluster (parent)              Backend Cluster (child)
├── HAProxy firewall ──────────────├── Jellyfin        (jellyfin.home.internal)
├── route-adapter (auto-config)    ├── Sonarr           (sonarr.home.internal)
├── external-dns → PiHole          ├── NZBGet            (nzbget.home.internal)
└── provisions backend cluster     └── self-managing after pivot
```

- Clusters provision themselves via CAPI on Proxmox
- The backend cluster becomes fully independent — delete the edge, it keeps running
- Services get bilateral mesh policies (Cilium L4 + Istio L7)
- DNS records created automatically in PiHole via external-dns
- HAProxy routes by hostname, config updated live from route discovery
- Flux watches this repo — commit a YAML, it deploys in minutes

## Prerequisites

- Proxmox server with a VM template (see [examples/homelab](https://github.com/faultdomain/lattice/tree/main/examples/homelab))
- PiHole running (docker-compose in the Lattice repo)
- A GitHub PAT with repo read access (for Flux)

## Setup

```bash
# 1. Bootstrap
lattice install -f clusters/edge/cluster.yaml

# 2. Seed secrets (one time)
#    Flux git credentials (edge cluster)
kubectl --kubeconfig <edge-kubeconfig> create secret generic flux-git-credentials \
  -n lattice-secrets \
  --from-literal=username=git \
  --from-literal=password=ghp_YOUR_TOKEN
kubectl --kubeconfig <edge-kubeconfig> label secret flux-git-credentials \
  -n lattice-secrets lattice.dev/secret-source=true

#    PiHole credentials for external-dns (edge cluster)
kubectl --kubeconfig <edge-kubeconfig> create secret generic pihole-credentials \
  -n lattice-secrets \
  --from-literal=EXTERNAL_DNS_PIHOLE_PASSWORD='YOUR_PIHOLE_WEBPASSWORD_HASH'
kubectl --kubeconfig <edge-kubeconfig> label secret pihole-credentials \
  -n lattice-secrets lattice.dev/secret-source=true

#    WireGuard VPN credentials for NZBGet sidecar (backend cluster)
kubectl --kubeconfig <backend-kubeconfig> create secret generic vpn-credentials \
  -n lattice-secrets \
  --from-literal=private_key='YOUR_WG_PRIVATE_KEY' \
  --from-literal=public_key='YOUR_WG_SERVER_PUBLIC_KEY' \
  --from-literal=endpoint='YOUR_VPN_ENDPOINT:51820' \
  --from-literal=address='YOUR_WG_ADDRESS/32'
kubectl --kubeconfig <backend-kubeconfig> label secret vpn-credentials \
  -n lattice-secrets lattice.dev/secret-source=true
```

Done. Flux takes over from here:
1. Edge cluster reads `clusters/edge/` — deploys HAProxy, provisions backend
2. Lattice distributes Flux to the backend automatically
3. Backend cluster reads `clusters/backend/` — deploys media services
4. External-dns creates PiHole records for every advertised route
5. HAProxy discovers routes via heartbeats and updates its config live

## Adding a service

Two YAMLs: the service on the backend, and the hostname on HAProxy.

```yaml
# clusters/backend/media/my-app.yaml
apiVersion: lattice.dev/v1alpha1
kind: LatticeService
metadata:
  name: my-app
  namespace: media
spec:
  workload:
    containers:
      main:
        image: my-app:latest
        resources:
          limits:
            cpu: 500m
            memory: 256Mi
    service:
      ports:
        http:
          port: 8080
  advertise:
    allowedServices: ["edge/edge/haproxy-fw"]
```

Then add the hostname to HAProxy's ingress in `clusters/edge/edge-services/haproxy-fw.yaml`:

```yaml
  ingress:
    routes:
      # ... existing routes ...
      my-app:
        hosts: [my-app.home.internal]
```

Add both to their kustomizations, commit, push. Flux deploys the service, HAProxy discovers it via route propagation, external-dns creates the PiHole record from the edge HTTPRoute. Access it at `http://my-app.home.internal`.

## Adding a cluster

Add a `LatticeCluster` in the parent's directory and a `clusters/{name}/` directory. Lattice provisions it, distributes Flux, and the new cluster self-bootstraps from git.

## Structure

```
base/                            Shared across all clusters
├── trust-policy.yaml              Image signature verification
└── packages/
    ├── flux.yaml                  Flux on every cluster
    └── flux-bootstrap.yaml        Per-cluster git binding

clusters/
├── edge/                        Edge cluster (parent)
│   ├── cluster.yaml               Lattice install target
│   ├── backend-cluster.yaml       Provisions the backend
│   ├── dns.yaml                   PiHole DNSProvider (home.internal zone)
│   └── edge-services/             HAProxy + route-adapter
└── backend/                     Backend cluster (child)
    └── media/                     Jellyfin, Sonarr, NZBGet
```
