# Demo application

Most labs deploy the small nginx web app in [argocd-gitops-demo/](argocd-gitops-demo). The [config-only/](config-only) source is used for signature and permission experiments; the impersonation lab switches to the web app to demonstrate a denied Deployment.

The [rollout-canary/](rollout-canary/) and [rollout-bluegreen/](rollout-bluegreen/) Helm charts deploy separate progressive delivery labs with labeled pages, Services, and HTTP analysis. Each exposes an OpenShift Route by default; Kubernetes rendering disables Routes. Enable Ingress with a unique hostname in each chart's values. Edit [canary values](rollout-canary/values.yaml) or [blue/green values](rollout-bluegreen/values.yaml), commit, and push before syncing. See [lab 10](../docs/3-walkthrough.md#10-argo-rollouts) for approval, failure, and recovery exercises.

## Change the page

Edit [values.yaml](argocd-gitops-demo/values.yaml), commit, and push to the repo/branch in your demo profile. Argo CD reads Git. Page changes roll out new pods through a ConfigMap checksum.

| Setting | What it does | What to expect |
| --- | --- | --- |
| `message` | Text on the page | New text after Git sync and rollout |
| `environment` | Environment label on the page | ApplicationSet loads it from the matching environment file |
| `replicaCount` | Web pod count per app | That many pods after sync |
| `image.repository`, `image.tag` | Container to run | Image reference on the page and Deployment; image must be pullable |
| `route.enabled` | OpenShift HTTP Route (default: true) | Generated public hostname when `route.host` is blank |
| `ingress.enabled` | HTTP Ingress (default: false) | Needs controller, DNS, and `ingress.host`; disable Route on Kubernetes |

The ApplicationSet combines [values.yaml](argocd-gitops-demo/values.yaml) defaults with [values-dev.yaml](argocd-gitops-demo/values-dev.yaml), [values-stage.yaml](argocd-gitops-demo/values-stage.yaml), or [values-prod.yaml](argocd-gitops-demo/values-prod.yaml). Edit an environment file to change its message or other settings, then commit and push.

The Helm glob lab uses `values-d*.yaml` to select only dev.

## View the page

After the ApplicationSet apps are healthy:

```bash
bash scripts/demo.sh page
```

This prints the deployed dev Route/Ingress URL and a `curl --fail --show-error` command. Open that URL or run the printed command. Expect the page HTML with `dev` and the message from the dev values file. The router/controller must be reachable and DNS must resolve from your testing machine. If no hostname exists yet, wait for sync or configure exposure below.

On OpenShift, the default Route also provides HTTP access:

```bash
oc get route demo-dev -n demo-dev -o jsonpath='http://{.spec.host}{"\n"}'
```

Blank `route.host` lets OpenShift generate a unique hostname per app. A custom host must be unique per application. Routes do not configure TLS. Disable `route.enabled` to omit the Route; removing an existing one requires pruning during sync.

For Kubernetes, the renderer sets `route.enabled: false` in generated Applications. To expose HTTP through an installed Ingress controller, add per-app Helm values in the [lab source](../labs/applicationsets.yaml), then render and apply it again. Once synced, rerun `bash scripts/demo.sh page` to get its URL:

```yaml
# Under spec.template.spec.source.helm.valuesObject for the ApplicationSet:
route:
  enabled: false
ingress:
  enabled: true
  className: nginx
  host: 'demo-{{ .env }}.example.com'
```

Use your controller's IngressClass (`kubectl get ingressclass`) and point each hostname at it in DNS. OpenShift's class is usually `openshift-default`. Ingress serves HTTP without TLS; optional controller annotations go in `ingress.annotations`.

After saving the lab source, apply the configuration and discover the deployed URL:

```bash
bash scripts/render.sh --config demo.local.yaml
bash scripts/demo.sh run applicationsets
# After the apps have synced:
bash scripts/demo.sh page
```

**Expect:** the command prints your dev hostname and an HTTP test command. A missing hostname means exposure has not synced or is not configured. A DNS/connection error means the hostname or cluster entry point is unreachable; an HTTP error requires checking the Route/Ingress backend and app readiness.


## Build and publish the UBI nginx image

The [Containerfile](../container/Containerfile) builds a non-root nginx image serving port 8080. Publish the image configured in the chart before deploying if it is not already available. You need push access to the chosen repository:

```bash
podman login docker.io
podman build -f container/Containerfile -t docker.io/moosestack/argocd-gitops-demo:latest .
podman run --rm --user 10001:0 --cap-drop=ALL --security-opt=no-new-privileges \
  docker.io/moosestack/argocd-gitops-demo:latest
podman push docker.io/moosestack/argocd-gitops-demo:latest
```

**Expect:** nginx config validation succeeds, then the push reports a digest. Make the repository public or configure cluster pull credentials and Image Updater registry credentials. Build for the cluster's CPU architecture.

Using your own registry? Replace the image reference in these commands, [chart values](argocd-gitops-demo/values.yaml), [Image Updater lab](../labs/image-updater.yaml), [notification receiver](../labs/notifications.yaml), [canary values](rollout-canary/values.yaml), and [blue/green values](rollout-bluegreen/values.yaml). Commit and push sources; render and reapply changed labs.

For **Image Updater**, first wait for its initial digest override. Then change an image input such as [container/index.html](../container/index.html), rebuild, and push the same `latest` tag. Expect a new `latest@sha256:…` override and rollout after polling. Keep the chart tag at `latest`. Editing the chart's message changes the mounted page, not the image digest; the mounted page also hides the image's bundled HTML.

Check the chart locally with `helm lint apps/argocd-gitops-demo`. [Return to the walkthrough](../docs/3-walkthrough.md).
