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
| Egress | SSO provider (when SSO is enabled) | 443 | OIDC sign-in, from `auth-svc` only |
| Egress | Tempo (when Tempo is enabled) | 9411 | Trace export from Istio sidecars |

The object storage rule applies to every pod in `kasten-io`, because the Kasten services and the short-lived worker
pods they start all read and write backup data. With the default `storage-subnets` definition (`0.0.0.0/0` on 443),
that is any HTTPS endpoint, so narrow the definition to your storage endpoints in production.

Kasten's own NetworkPolicies are turned off when Big Bang NetworkPolicies are on, because they allow the gateway and
aggregated API from every namespace.

### Monitoring

When Prometheus or Alloy metrics scraping is enabled:

- A ServiceMonitor scrapes every Kasten service. Labels are adjusted to match Kasten's own Prometheus, so the upstream
  dashboards work against Big Bang Prometheus.
- A PrometheusRule alerts on missing metrics, down services, pods that are not ready, and failed Kasten actions
  (backup, export, restore).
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
| `kasten-worker-pods` | `restrict-capabilities` | Pods in `kasten-io` labeled `createdBy: kanister` or `createdBy: Kasten-K10` | The short-lived pods that export and restore backup data (`data-mover-svc`, `create-repo`, `repo-access-kopia`, `copy-vol-data`, `restore-data`) add `CHOWN`, `FOWNER`, and `DAC_OVERRIDE` to read and write volume data owned by any user |
| `kasten-auto-mount` | `disallow-auto-mount-service-account-token` | All pods in `kasten-io` | Every Kasten service has its own service account and calls the Kubernetes API with its token; the upstream chart cannot turn automounting off |

Two kinds of worker pod need more than these exceptions:

- **Volume data pods.** When a policy exports volume data, or a restore reads it back, Kasten starts `copy-vol-data`
  and `restore-data` pods in `kasten-io`. By default they run as root, which `require-non-root-user` and
  `require-non-root-group` deny, so the export or restore fails. Tell Kasten which user and group to use for the
  volumes with a `StorageSecurityContext`, bound to the StorageClass. The pods then run as that user and no further
  exception is needed:

  ```yaml
  apiVersion: config.kio.kasten.io/v1alpha1
  kind: StorageSecurityContext
  metadata:
    name: app-volumes
    namespace: kasten-io
  spec:
    security:
      userId: 1001
      groupId: 1001
  ---
  apiVersion: config.kio.kasten.io/v1alpha1
  kind: StorageSecurityContextBinding
  metadata:
    name: app-volumes
    namespace: kasten-io
  spec:
    storageSecurityContextRef:
      name: app-volumes
      namespace: kasten-io
    subjects:
      - kind: StorageClass
        name: <storage class>
  ```

  Use a user and group that can read the application's files. Bind to the StorageClass: a binding to a
  PersistentVolumeClaim alone does not cover export, because Kasten copies from a clone of the snapshot. Local CSI
  snapshots do not start these pods.
- **Kanister blueprint pods.** Blueprint actions run as root by default (`upstream.forceRootInBlueprintActions`),
  and can run in the namespaces Kasten backs up. Set that value to `false`, or add a policy exception for the
  namespaces involved, before you use blueprints.

### OpenShift

When `openshift` is true, Big Bang sets `upstream.scc.create` so that Kasten installs its SecurityContextConstraints,
and the package adds the Istio CNI NetworkAttachmentDefinition to `kasten-io`.

### Single Sign-On (SSO)

Without SSO, the dashboard requires a Kubernetes service account token. Kasten grants access through Kubernetes RBAC,
so create a service account, bind it to the Kasten roles the chart installs, and create a token for it:

```shell
kubectl -n kasten-io create serviceaccount dashboard-admin
kubectl create clusterrolebinding kasten-dashboard-admin --clusterrole=k10-admin --serviceaccount=kasten-io:dashboard-admin
kubectl -n kasten-io create rolebinding dashboard-admin --role=k10-ns-admin --serviceaccount=kasten-io:dashboard-admin
kubectl -n kasten-io create token dashboard-admin --duration=24h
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

Big Bang then configures Kasten's OIDC sign-in as follows:

- The provider URL is the global `sso.url` (or `sso.oidc.host` and `sso.oidc.realm`).
- The requested scopes are `openid profile email`. Keycloak rejects a scope the client does not define, so `groups` is
  not requested. Add a group membership mapper to the client so that the token carries the groups claim. To request
  other scopes, set `packages.kasten.values.upstream.auth.oidcAuth.scopes`.
- The user name and group claims come from `sso.oidc.claims.email` and `sso.oidc.claims.groups`.
- When `sso.certificateAuthority.cert` is set, Big Bang creates a ConfigMap with that certificate in `kasten-io` and
  points Kasten at it (`upstream.cacertconfigmap`), so Kasten trusts an identity provider with a private certificate
  authority. Kasten adds the certificate to its trust store for all outbound TLS, including object storage.

## Values consumers may need to set

| Value | When |
| --- | --- |
| `networkPolicies.egress.definitions.storage-subnets` | Narrow object storage egress from `0.0.0.0/0:443` to your endpoints, or add the port your storage uses |
| `packages.kasten.values.bb-common.networkPolicies.egress.from["*"].to` | Object storage that the definition above does not cover: `k8s` for an in-cluster service such as Big Bang's MinIO (`minio/*:9000: true`), or `cidr` for an address and port such as `172.30.0.0/16:3900` |
| `packages.kasten.values.bb-common.routes.outbound` | Sidecar mode only: a ServiceEntry for each external object storage host, because the Sidecar resource blocks unknown hosts (`REGISTRY_ONLY`) |
| `packages.kasten.values.upstream.global.persistence.*` | PVC sizes and StorageClass |
| `packages.kasten.values.upstream.license` | License for more than 5 worker nodes |
| `packages.kasten.values.upstream.eula` | Accept the EULA at install time (`accept`, `company`, `email`) instead of in the dashboard |
| `packages.kasten.values.upstream.auth.k10AdminUsers` / `k10AdminGroups` | Who gets Kasten admin rights |
| `packages.kasten.values.upstream.forceRootInBlueprintActions` | Set to `false` so Kanister blueprint pods do not run as root (see [Kyverno](#kyverno)) |
| `packages.kasten.releaseName` | Release name. Defaults to `k10`. Changing it also moves the dashboard and Kasten's own Prometheus to `/<release name>/` |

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
- Optional: a CSI driver with snapshot support, S3-compatible or other object storage for location profiles
  (see [Big Bang storage options](../../community/development/bigbang-storage-options.md)), and Keycloak for SSO.
