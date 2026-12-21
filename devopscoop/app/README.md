# app

A generic application chart that extends the default `helm create` boilerplate.
Use it to deploy web services, workers, and stateful workloads on Kubernetes.

## Features

- `Deployment` or `StatefulSet` via `workloadType`
- Init containers, custom command/args
- Multiple env-var injection patterns (`envConfigMap`, `envSecret`, `env`, `secrets`)
- Ingress and Gateway API HTTPRoute (independent toggles)
- Horizontal Pod Autoscaler
- PodDisruptionBudget (auto-disabled when `replicaCount <= 1`)
- ServiceAccount, volumes, probes, affinity, tolerations, topology spread constraints
- Pod DNS (`dnsPolicy`, `dnsConfig`) and `terminationGracePeriodSeconds`
- Rolling checksum annotations on config changes

## Install

```sh
helm install my-app oci://registry.gitlab.com/devopscoop/charts/app \
  --set image.repository=registry.example.com/your-app \
  --set image.tag=1.2.3
```

You must set `image.repository` and `image.tag` to your own application's
image. The chart's default, `registry.invalid/your-app`, is a placeholder on a
reserved domain that can never resolve, so it cannot be pulled.

The chart is also published to `oci://ghcr.io/devopscoop/charts/app` and
`oci://codeberg.org/devopscoop/charts/app`.

## Configuration

Every value is documented in
[`values.yaml`](https://gitlab.com/devopscoop/charts/-/blob/main/devopscoop/app/values.yaml).
To see the defaults for the version you are installing:

```sh
helm show values oci://registry.gitlab.com/devopscoop/charts/app
```

## Verify

Charts on GitHub and GitLab are signed with [cosign](https://docs.sigstore.dev/cosign/)
(keyless) from version 1.0.2. Charts on Codeberg are not signed.

```sh
# GitHub
cosign verify ghcr.io/devopscoop/charts/app:<version> \
  --certificate-identity https://github.com/devopscoop/charts/.github/workflows/helm.yaml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com

# GitLab
cosign verify registry.gitlab.com/devopscoop/charts/app:<version> \
  --certificate-identity https://gitlab.com/devopscoop/charts//.gitlab-ci.yml@refs/heads/main \
  --certificate-oidc-issuer https://gitlab.com
```

## More

FluxCD and Helmfile examples, design rationale, and contribution guidelines
are in the [source repository](https://gitlab.com/devopscoop/charts).
