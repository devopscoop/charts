#!/usr/bin/env bash

# https://vaneyckt.io/posts/safer_bash_scripts_with_set_euxo_pipefail/
# Not using "-x" because we aren't debugging.
set -Eeuo pipefail

# We get unbound var err if we don't set arg
arg="${1:-}"

echo "$helm_password" | helm registry login -u "$helm_username" --password-stdin "$helm_registry"

# `helm push` only handles charts, so we use oras to push the ArtifactHub
# repository metadata artifact (see the oras push in the loop below). Install it
# if the CI image doesn't already ship it. CI runners here are linux/amd64.
if ! command -v oras &> /dev/null; then
  oras_version="1.2.0"
  wget -q -O - "https://github.com/oras-project/oras/releases/download/v${oras_version}/oras_${oras_version}_linux_amd64.tar.gz" \
    | tar -xzf - -C /usr/local/bin oras
fi

# oras keeps its credential store separate from helm's, so log in again.
echo "$helm_password" | oras login -u "$helm_username" --password-stdin "$helm_registry"

# Chart signing is opt-in per CI: the CI config exports cosign_sign=true when it
# can hand cosign an OIDC identity token for keyless signing (GitHub Actions
# and GitLab CI can; Woodpecker cannot, so Codeberg charts are unsigned).
# cosign is pinned by version and checksum, and keeps its own registry login.
if [[ ${cosign_sign:-} == 'true' ]]; then
  if ! command -v cosign &> /dev/null; then
    cosign_version="3.1.6"
    cosign_sha256="318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6"
    wget -q -O /usr/local/bin/cosign "https://github.com/sigstore/cosign/releases/download/v${cosign_version}/cosign-linux-amd64"
    echo "${cosign_sha256}  /usr/local/bin/cosign" | sha256sum -c -
    chmod +x /usr/local/bin/cosign
  fi
  echo "$helm_password" | cosign login -u "$helm_username" --password-stdin "$helm_registry"
fi

# Reproducible builds: every CI should produce a byte-identical chart for the
# same commit, so the digests match across registries. Two timestamps get in
# the way, and both are pinned to the commit time:
#   - `helm package` stamps each file in the tarball with its mtime (checkout
#     time on the runner) unless SOURCE_DATE_EPOCH is set.
#   - `helm push` sets the manifest's org.opencontainers.image.created
#     annotation from the .tgz file's mtime, rendered in the local timezone -
#     hence the `touch` before the push below, and TZ=UTC.
# safe.directory is passed inline because CI checkouts are often owned by a
# different user than the one running this script, which git refuses to read.
export TZ=UTC
SOURCE_DATE_EPOCH="$(git -c safe.directory="$PWD" log -1 --no-show-signature --format=%ct)"
export SOURCE_DATE_EPOCH

#helm lint ${registry_namespace}/*
helm lint "devopscoop/app"

#for chart in devopscoop/*; do
for chart in devopscoop/app; do
  chart_name=$(echo "$chart" | cut -d/ -f2)
  chart_version=$(grep '^version: ' "${chart}/Chart.yaml" | cut -d' ' -f 2)

  # For RC builds, append the RC suffix with a calver timestamp.
  if [[ $arg == 'push-rc' ]]; then
    chart_version="${chart_version}-rc.$(date -u +%Y%m%d%H%M%S)"
    helm package "${chart}" --version "${chart_version}"
  else
    helm package "${chart}"
  fi

  # If chart already exists in the chart repository, don't push.
  if helm pull "oci://${helm_registry}/${registry_namespace}/${chart_name}" --version "${chart_version}" &> /dev/null; then
    echo -e "\e[31mWARNING: Chart ${chart_name} version ${chart_version} already exists in the repository.\nThis means that the chart's code has not changed, or you forgot to update the version in Chart.yaml.\e[0m"
  else
    if [[ $arg == 'push' || $arg == 'push-rc' ]]; then
      touch -d "@${SOURCE_DATE_EPOCH}" "${chart_name}-${chart_version}.tgz"
      helm push "${chart_name}-${chart_version}.tgz" "oci://${helm_registry}/${registry_namespace}"
    fi
  fi

  # Sign the chart with cosign (keyless). The signature is stored next to the
  # chart in the registry and doesn't change the chart's digest. This runs even
  # when the push above was skipped, and signs only if no valid signature is
  # found, so a run that failed between push and sign heals on retry instead of
  # leaving that version unsigned forever. The verify here only asks "is there
  # any valid Sigstore signature"; consumers should pin the identity.
  if [[ ${cosign_sign:-} == 'true' && ( $arg == 'push' || $arg == 'push-rc' ) ]]; then
    chart_ref="${helm_registry}/${registry_namespace}/${chart_name}"
    chart_digest=$(oras resolve "${chart_ref}:${chart_version}")
    if cosign verify --certificate-identity-regexp '.*' --certificate-oidc-issuer-regexp '.*' "${chart_ref}@${chart_digest}" &> /dev/null; then
      echo "Chart ${chart_name} version ${chart_version} is already signed."
    else
      cosign sign --yes "${chart_ref}@${chart_digest}"
    fi
  fi

  # Push the ArtifactHub repository metadata under the reserved `artifacthub.io`
  # tag. OCI registries have no raw-file URL like git repos, so this is how
  # ArtifactHub reads ownership/verification info from artifacthub-repo.yml.
  # Pushed on both `push` and `push-rc` so the metadata is always present.
  if [[ $arg == 'push' || $arg == 'push-rc' ]]; then
    oras push "${helm_registry}/${registry_namespace}/${chart_name}:artifacthub.io" \
      --config /dev/null:application/vnd.cncf.artifacthub.config.v1+yaml \
      artifacthub-repo.yml:application/vnd.cncf.artifacthub.repository-metadata.layer.v1.yaml
  fi
done
