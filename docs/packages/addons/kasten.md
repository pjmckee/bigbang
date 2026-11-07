# Kasten

## Overview

[Veeam Kasten](https://docs.kasten.io/latest/) (also called Kasten K10) is a Kubernetes data protection platform.
It backs up and restores applications (namespaces), including their resources and persistent volume data,
exports restore points to object storage, and supports disaster recovery and moving applications between clusters.

Big Bang deploys Kasten as release `k10` in the `kasten-io` namespace, from the
[Kasten package](https://repo1.dso.mil/big-bang/product/packages/kasten), using Iron Bank images.

## Enabling Kasten

```yaml
packages:
  kasten:
    enabled: true
```

Kasten also needs:

- **Nodes whose CPUs expose the x86-64-v3 instruction set** (AVX2, BMI1/2, FMA, F16C, LZCNT, MOVBE). The Iron Bank
  Kasten images are built on UBI 10, whose glibc refuses to start on older CPUs with
  `Fatal glibc error: CPU does not support x86-64-v3`. Check virtual machines too: some hypervisor CPU models
  (for example QEMU/KVM `kvm64` or `x86-64-v2`, VMware EVC baselines below Haswell, VirtualBox before 7.2) hide FMA or
  F16C even when the host CPU has them. On a node, `/lib64/ld-linux-x86-64.so.2 --help` must list
  `x86-64-v3 (supported, searched)`.
- A default StorageClass for its own PVCs (about 70 GiB by default; see [Storage](#storage)).
- A CSI driver with a `VolumeSnapshotClass` if you want volume snapshots.
- A location profile (object storage or NFS) if you want backups to leave the cluster.

## Big Bang Touch Points

```mermaid
graph LR
  subgraph "Kasten (kasten-io)"
    gateway --> kasten-services["Kasten services"]
    aggregatedapis["aggregatedapis-svc"]
    k10prom["Kasten Prometheus"]
  end

  user((User)) --> igw["Istio ingress gateway"] --> gateway
  kubeapi["Kubernetes API"] --> aggregatedapis
  kasten-services --> kubeapi
  kasten-services --> objstore["Object storage (location profile)"]

  subgraph "Monitoring"
    prometheus["Prometheus"] --> kasten-services
    grafana["Grafana"] --> prometheus
  end

  subgraph "Logging"
    alloy["Alloy"] --> loki["Loki"]
  end
  kasten-services -. pod logs .-> alloy
```

### Istio

- The `kasten-io` namespace joins the mesh in the global mode: ambient (default) or sidecar.
- The dashboard is published at `https://kasten.<domain>/` through the public gateway. `/` redirects to `/k10/`.
  Use `packages.kasten.ingress.gateway` to choose another gateway.
- The Kubernetes API server calls Kasten's aggregated API server (`aggregatedapis-svc`, port 10250) from outside the mesh,
  using its own TLS. Without the following, the `*.kio.kasten.io` APIServices report `FailedDiscoveryCheck` and Kasten
  restore points and actions cannot be read or created:
  - Ambient mode: the package adds a PeerAuthentication that sets only port 10250 to PERMISSIVE.
  - Sidecar mode: the package annotates Kasten pods with `traffic.sidecar.istio.io/excludeInboundPorts: "10250"`.
    Kasten names that Service port `http`, so a sidecar would otherwise parse the TLS handshake as plaintext HTTP and drop it.
- AuthorizationPolicies are generated from the NetworkPolicies (always on in ambient mode).

### Network Policies

When `networkPolicies.enabled` is true (the default), the namespace is default-deny with these allows:

| Direction | Peer | Ports | Purpose |
| --- | --- | --- | --- |
| Ingress | Kubernetes API (`networkPolicies.ingress.definitions.kubeAPI`) | 10250 | Aggregated APIs |
| Ingress | Istio ingress gateway | 8000 | Dashboard |
| Ingress | Prometheus, Alloy metrics | 8000-8003 | Metrics |
| Egress | Kubernetes API | 443/6443 | Kasten controllers |
| Egress | `networkPolicies.egress.definitions.storage-subnets` | 443 | Object storage for location profiles |
| Egress | SSO provider (when SSO is enabled) | 443 | OIDC sign-in |

Kasten's own NetworkPolicies are turned off when Big Bang NetworkPolicies are on, because they allow the gateway and
aggregated API from every namespace.

### Monitoring

When Prometheus or Alloy metrics scraping is enabled:

- A ServiceMonitor scrapes every Kasten service. Labels are adjusted to match Kasten's own Prometheus, so the upstream
  dashboards work against Big Bang Prometheus.
- A PrometheusRule alerts on missing metrics, down services, and pods that are not ready.
- With Grafana enabled, the Kasten dashboards ("Kasten Health", "Kasten Catalog", and "Kasten REST API") are installed, and the Kasten UI links to Grafana.

Kasten keeps its own Prometheus (`prometheus-server` in `kasten-io`), which its dashboard and reports use. Do not disable it.

### Logging

Kasten writes its logs to stdout. Alloy collects them from every pod and ships them to Loki; query them in Grafana with
`{namespace="kasten-io"}`. Kasten also keeps an internal copy (`logging-svc`) for its support bundles.

### Kyverno

Kasten runs as non-root with dropped capabilities, read-only root filesystems, and RuntimeDefault seccomp.
Big Bang adds these Kyverno policy exceptions when Kasten is enabled:

| Exception | Policy | Pods | Why |
| --- | --- | --- | --- |
| `kasten-upgrade-init` | `restrict-capabilities` | `catalog-svc`, `jobs-svc`, `logging-svc`, `metering-svc` in `kasten-io` | The `upgrade-init` init container adds `CHOWN` and `FOWNER` to fix ownership of existing data on upgrade |

### Single Sign-On (SSO)

Without SSO, the dashboard requires a Kubernetes service account token. Create one with:

```shell
kubectl -n kasten-io create token gateway --duration=24h
```

To sign in with Keycloak (or another OIDC provider), create a client whose redirect URI is
`https://kasten.<domain>/k10/auth-svc/v0/oidc/redirect`, then set:

```yaml
sso:
  url: https://login.dso.mil/auth/realms/baby-yoda
packages:
  kasten:
    sso:
      enabled: true
      client_id: <client id>
      client_secret: <client secret>
    values:
      upstream:
        auth:
          # Users or groups that get Kasten admin rights
          k10AdminGroups:
            - <group>
```

## Values consumers may need to set

| Value | When |
| --- | --- |
| `networkPolicies.egress.definitions.storage-subnets` | Narrow object storage egress from `0.0.0.0/0:443` to your endpoints, or add the port your storage uses |
| `packages.kasten.values.bb-common.networkPolicies.egress.from["*"].to.k8s` | In-cluster object storage, such as `minio/minio-instance:9000` |
| `packages.kasten.values.bb-common.routes.outbound` | Sidecar mode only: a ServiceEntry for each external object storage host, because the Sidecar resource blocks unknown hosts (`REGISTRY_ONLY`) |
| `packages.kasten.values.upstream.global.persistence.*` | PVC sizes and StorageClass |
| `packages.kasten.values.upstream.license` | License for more than 5 worker nodes |
| `packages.kasten.values.upstream.eula` | Accept the EULA at install time (`accept`, `company`, `email`) instead of in the dashboard |
| `packages.kasten.values.upstream.auth.k10AdminUsers` / `k10AdminGroups` | Who gets Kasten admin rights |
| `packages.kasten.releaseName` | Release name; also changes the dashboard path. Defaults to `k10` |

All upstream chart values are available under `packages.kasten.values.upstream`; see the
[upstream values](https://artifacthub.io/packages/helm/kasten/k10?modal=values).

## Storage

Kasten creates PVCs for its catalog, jobs, logging, and metering services and its Prometheus (about 70 GiB in total
by default) in the default StorageClass. Location profiles (where exported backups go) are created in the dashboard or
as `profiles.config.kio.kasten.io` resources.

## High Availability

Kasten runs one replica of most services. The executor scales with `upstream.limiter.executorReplicas`. See the
[Kasten documentation](https://docs.kasten.io/latest/) for sizing.

## Licensing

Kasten is commercial software from Veeam. The free edition covers up to 5 worker nodes (50 for the first 30 days).
See [Licensing](../../concepts/licensing.md).

## Dependencies

- A default StorageClass.
- Optional: a CSI driver with snapshot support, object storage (for example MinIO with `packages.minio`), and Keycloak for SSO.
