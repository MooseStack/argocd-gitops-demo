# Application sources

Argo CD reads these files from the repository URL and revision you choose when rendering. Commit and push changes before expecting an Application to update.

| Folder | Purpose |
| --- | --- |
| [argocd-gitops-demo/](argocd-gitops-demo) | Helm chart for the small non-root web app used by most labs |
| [config-only/](config-only) | A ConfigMap used by the impersonation and source integrity labs |
| [forbidden/](forbidden) | A ServiceAccount that the impersonated identity must fail to create |

To change the web page or image, edit [argocd-gitops-demo/values.yaml](argocd-gitops-demo/values.yaml). The [env/](argocd-gitops-demo/env) files demonstrate Argo CD's Helm values-file glob support. Applications set their environment through Helm overrides.

The Deployment includes a checksum of the page ConfigMap, so changing any page value triggers a pod rollout and refreshes the displayed content during the demo.

## View the page over HTTP

### OpenShift Route (automatic hostname)

Enable a native HTTP Route in the application's Helm values (or `spec.source.helm.valuesObject` in its Argo CD Application):

```yaml
ingress:
  enabled: false
route:
  enabled: true
  host: ""
```

When `route.host` is blank, the chart omits the host field and OpenShift generates a hostname under the cluster's apps domain. You can instead set `route.host` to a custom hostname. Optional router annotations go in `route.annotations`. The Route forwards HTTP to the chart's Service on port 8080 without configuring TLS.

For the [ApplicationSet](../labs/applicationsets.yaml), add these values under `spec.template.spec.source.helm.valuesObject`. Each application's Route gets its own generated hostname. Commit and push your changes, reapply the core lab to allow Route resources, update the ApplicationSet, and sync the applications. Find the URL after syncing:

```bash
oc get route -n demo-dev
oc get route demo-dev -n demo-dev -o jsonpath='http://{.spec.host}{"\n"}'
```

Set `route.enabled: false` to stop rendering the Route. Argo CD removes an existing Route when pruning is enabled or you sync with prune selected. Route support is disabled by default and requires OpenShift; use Ingress on Kubernetes.

### Kubernetes Ingress (explicit hostname)

The chart supports a standard Kubernetes Ingress on both Kubernetes and OpenShift. Enable it in the application's Helm values (or `spec.source.helm.valuesObject` in its Argo CD Application):

```yaml
ingress:
  enabled: true
  className: openshift-default
  host: demo-dev.apps.your-cluster.example.com
```

On Kubernetes, use your installed controller's IngressClass instead; list available classes with `kubectl get ingressclass`. You need a running Ingress controller. You can leave `className` empty if the cluster has a default class. On OpenShift, use `openshift-default` and a hostname under your cluster's apps domain (`oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}'`). OpenShift creates a managed Route from the Ingress.

Point the hostname's DNS record at the ingress controller, then open `http://demo-dev.apps.your-cluster.example.com/`. The Ingress forwards `/` to the chart's Service on port 8080 and does not configure TLS. Optional controller settings go in `ingress.annotations`.

Use a unique hostname for each application/environment. For the [ApplicationSet](../labs/applicationsets.yaml), add the values under `spec.template.spec.source.helm.valuesObject`, using a host such as `demo-{{ .env }}.apps.your-cluster.example.com`. Commit and push your changes, reapply the core lab to allow Ingress resources, and update the ApplicationSet before syncing the applications. Ingress is disabled by default until you supply a hostname.

## Build and publish the UBI nginx image

The [Containerfile](../container/Containerfile) builds on Red Hat's `registry.access.redhat.com/hi/nginx:1.30` image. The demo publishes the mutable `latest` tag, which Image Updater tracks by digest. It serves HTTP on port 8080, logs to stdout/stderr, and keeps runtime files in `/tmp` for arbitrary non-root OpenShift UIDs. The chart mounts its page at `/usr/share/nginx/html`; the notification sink replaces `/etc/nginx/conf.d` with its own configuration.

From the repository root, build and publish the initial image before deploying the labs:

```bash
podman build -f container/Containerfile -t docker.io/moosestack/argocd-gitops-demo:latest .
podman login docker.io
podman push docker.io/moosestack/argocd-gitops-demo:latest
```

Make the Docker Hub repository public for anonymous cluster pulls, or configure image pull credentials in each demo namespace and registry credentials for Image Updater. Build for the cluster's CPU architecture; publish a multi-architecture manifest if the cluster uses multiple architectures.

Smoke-test locally before pushing (the arbitrary UID and dropped capabilities match the cluster's restrictions):

```bash
podman run --rm --user 10001:0 --cap-drop=ALL --security-opt=no-new-privileges \
  docker.io/moosestack/argocd-gitops-demo:latest -t
podman run --rm --name gitops-demo-web --user 10001:0 --cap-drop=ALL \
  --security-opt=no-new-privileges -p 8080:8080 \
  docker.io/moosestack/argocd-gitops-demo:latest
# In another terminal:
curl --fail http://127.0.0.1:8080/
# Stop the foreground container with Ctrl-C.
```

For the Image Updater lab, publish `latest` and wait for the initial deployment and digest override. Then change an image input, such as the text in [container/index.html](../container/index.html), and repeat the build and push commands with the same `latest` tag. The `digest` strategy detects the changed registry digest and writes a Helm tag override such as `latest@sha256:…`, which triggers an automatic rollout. Keep the chart's tag at `latest`. Changing only the chart's ConfigMap does not change the container image digest.

Check the chart locally from the repository root:

```bash
helm lint apps/argocd-gitops-demo
helm template demo apps/argocd-gitops-demo
```

These changes can affect several labs at once. Run the walkthrough's failure experiments before starting promotion, or use a separate demo branch.

[Back to the demo](../README.md) · [Walkthrough](../docs/walkthrough.md)
