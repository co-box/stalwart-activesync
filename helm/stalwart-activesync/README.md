# stalwart-activesync Helm chart

Deploys the [stalwart-activesync](https://github.com/co-box/stalwart-activesync) Exchange ActiveSync gateway next to an existing Stalwart installation. Phones talk EAS to the gateway; the gateway talks JMAP to Stalwart.

The chart is published as an OCI artifact on GHCR:

```sh
helm install eas oci://ghcr.io/co-box/charts/stalwart-activesync --version 0.1.0 \
  --namespace mail \
  --set stalwart.url=http://stalwart.mail.svc.cluster.local:8080 \
  --set publicUrl=https://mail.example.org
```

```sh
helm show values oci://ghcr.io/co-box/charts/stalwart-activesync --version 0.1.0
```

## What it creates

| Resource | When |
| --- | --- |
| Deployment (1 replica, `Recreate`) | always; SQLite state cannot be shared, so the chart refuses `replicaCount > 1` with SQLite |
| Service (`http`, port 8080) | always |
| PersistentVolumeClaim for `/data` | `persistence.enabled` (default) and no `existingClaim`; kept on uninstall unless `persistence.retain=false` |
| Secret with the admin token | `admin.enabled` (default) and no `existingSecret`; generated once and reused on upgrades |
| Ingress | `ingress.enabled` |
| HTTPRoute (Gateway API) | `httpRoute.enabled` |
| ServiceMonitor | `metrics.serviceMonitor.enabled` |
| NetworkPolicy | `networkPolicy.enabled` |
| ServiceAccount | `serviceAccount.create` (no API token mounted) |

The pod runs as the image's non-root user with a read-only root filesystem, all capabilities dropped and the `RuntimeDefault` seccomp profile.

## Routing

Only the ActiveSync endpoint and autodiscover belong on the public mail host:

- `/Microsoft-Server-ActiveSync` (prefix)
- `/autodiscover/autodiscover.xml`, `/Autodiscover/Autodiscover.xml`, `/AutoDiscover/AutoDiscover.xml`

The Ingress and HTTPRoute templates route exactly these paths, so an existing Ingress for Stalwart on the same host keeps everything else. `/admin` and `/metrics` are never exposed; reach them through the Service or `kubectl port-forward`.

`Ping` and `Sync` are long-polling requests held open for up to an hour. With `ingress.className` containing `nginx`, the chart sets ingress-nginx timeouts (3900 s), the body size limit (`config.maxBodyMb`) and unbuffered uploads; set `ingress.nginxDefaults=false` to manage these yourself. Values in `ingress.annotations` always win. For the HTTPRoute, `httpRoute.timeout` (default `65m`) sets the request timeouts. Other controllers (Traefik, HAProxy, cloud load balancers) need an equivalent timeout of at least an hour.

`publicUrl` may be left empty when an Ingress or HTTPRoute is enabled: it then defaults to `https://<first host>`.

## Examples

ingress-nginx with cert-manager, an existing admin Secret and Prometheus:

```yaml
stalwart:
  url: http://stalwart.mail.svc.cluster.local:8080
admin:
  existingSecret: eas-admin          # kubectl create secret generic eas-admin --from-literal=admin-token=...
ingress:
  enabled: true
  className: nginx
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
  hosts:
    - host: mail.example.org
    - host: autodiscover.example.org
  tls:
    - secretName: mail-example-org-tls
      hosts: [mail.example.org, autodiscover.example.org]
metrics:
  serviceMonitor:
    enabled: true
    labels:
      release: kube-prometheus-stack
resources:
  requests: {cpu: 50m, memory: 64Mi}
  limits: {memory: 512Mi}
```

Gateway API:

```yaml
stalwart:
  url: http://stalwart.mail.svc.cluster.local:8080
httpRoute:
  enabled: true
  parentRefs:
    - name: public
      namespace: gateway-system
      sectionName: https
  hostnames: [mail.example.org]
```

Argo CD / Flux: `lookup` returns nothing during client-side rendering, so the generated admin token would change on every sync. Use `admin.existingSecret` (e.g. from External Secrets or Sealed Secrets) or set `admin.token`.

## Values

| Key | Default | Description |
| --- | --- | --- |
| `stalwart.url` | `""` (required) | Stalwart's HTTP root as seen from the cluster |
| `stalwart.rewriteUrls` | `true` | Use `stalwart.url` for JMAP, blobs and push instead of the public URLs in Stalwart's session |
| `publicUrl` | `""` | Public origin phones use; derived from the first ingress/HTTPRoute host when empty |
| `config.trustForwarded` | `true` | Take the client IP from `X-Forwarded-For` |
| `config.maxBodyMb` | `50` | Largest request body |
| `config.authCacheSecs` | `300` | How long a successful login is reused |
| `config.requireProvisioning` | `true` | Refuse commands from unprovisioned devices |
| `config.logLevel` | `info` | `RUST_LOG` filter |
| `databaseUrl` | `""` | State database; default `sqlite://<persistence.mountPath>/eas.db` |
| `admin.enabled` | `true` | Enable the admin API |
| `admin.token` | `""` | Admin bearer token; generated when empty |
| `admin.existingSecret` / `admin.existingSecretKey` | `""` / `admin-token` | Read the token from an existing Secret |
| `image.repository` | `ghcr.io/co-box/stalwart-activesync` | Image |
| `image.tag` | `""` | Defaults to the chart's `appVersion` |
| `image.digest` | `""` | Pin by digest; overrides the tag |
| `imagePullSecrets` | `[]` | Needed while the image package is private |
| `persistence.enabled` | `true` | Persist `/data` |
| `persistence.existingClaim` | `""` | Use an existing PVC |
| `persistence.storageClass` | `""` | `-` disables dynamic provisioning |
| `persistence.size` | `1Gi` | |
| `persistence.retain` | `true` | Keep the PVC on uninstall |
| `service.type` / `service.port` | `ClusterIP` / `8080` | |
| `ingress.*` | disabled | See [Routing](#routing) |
| `httpRoute.*` | disabled | See [Routing](#routing) |
| `metrics.podAnnotations` | `false` | Add `prometheus.io/*` annotations |
| `metrics.serviceMonitor.*` | disabled | prometheus-operator ServiceMonitor |
| `networkPolicy.from` / `networkPolicy.egress` | `[]` | Allowed sources; egress rules (DNS is added automatically) |
| `extraEnv`, `extraEnvFrom` | `[]` | Extra environment (templated) |
| `extraVolumes`, `extraVolumeMounts`, `initContainers`, `sidecars` | `[]` | Pod extensions |
| `extraObjects` | `[]` | Extra manifests rendered with the release (templated) |
| `resources`, `nodeSelector`, `tolerations`, `affinity`, `topologySpreadConstraints`, `priorityClassName` | | Scheduling |
| `podSecurityContext`, `securityContext` | hardened | |
| `livenessProbe`, `readinessProbe`, `startupProbe` | enabled | All on `/healthz` |
| `tests.enabled` | `true` | `helm test` pod calling `/healthz` |

`values.yaml` documents every key; `values.schema.json` validates types on install.

## Releasing

The [Helm workflow](../../.github/workflows/helm.yml) lints and renders the chart on every change and, on the default branch, pushes `oci://ghcr.io/<owner>/charts/stalwart-activesync` when the `version` in `Chart.yaml` is not published yet. To release, bump `version` (and `appVersion` when it should deploy a newer gateway image, tagged by pushing `v<appVersion>`).
