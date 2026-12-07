# Helm Artifact Release Contract

## Status

Release contract implemented by the Helm artifact publisher and chart checks.
The first public artifacts still require a trusted `memoryhub/vX.Y.Z` tag and
the GitHub package permissions and visibility described below.

## Version contract

- A coordinated platform release uses a Git tag in the form
  `memoryhub/vX.Y.Z` (semantic version, without the leading `v` in chart
  metadata).
- `charts/memoryhub/Chart.yaml` uses the same `X.Y.Z` for `version` and
  `appVersion`.
- The MCP, auth, UI, and migration images use that same version as their
  release tag and also receive a commit-specific `sha-<git-commit>` tag.
- The publisher rejects a tag when its version does not match the chart and
  application image versions. It applies the same version and commit tags to
  the migration image and refuses to overwrite existing package tags. A retry
  may reuse an existing artifact only after verifying the matching digest or
  packaged chart contents.
- Image digests should be recorded for each release. Operators can use the
  chart's existing digest setting when they need to pin an exact image.
- The publisher attaches a release manifest containing the chart reference,
  chart digest, image tags, image digests, and source commit to the GitHub
  release.

The publisher treats image tags as immutable. It pushes each commit-specific
`sha-<git-commit>` tag before the release-version tag. If a run stops after the
commit tag is published, a retry reuses that image to finish the version tag;
if both tags exist, it continues only when they resolve to the same digest. An
existing chart version is reused only when its packaged files match the source
chart. The GitHub release is created as a draft and published only after its
assets upload, so an interrupted upload can be resumed. Publisher runs for the
same release tag are serialized. Registry tags can still be changed by someone
with separate package-management access, so production deployments that
require immutable references should pin the recorded image digests. The
Containerfiles currently use mutable UBI `latest` base-image tags and Python
requirements are not all locked; the release is source-traceable but not
guaranteed to be bit-for-bit reproducible. Pinning base-image digests and
fully locking build dependencies is a follow-up needed for that stronger
reproducibility guarantee.

## Registry contract

GHCR is the selected registry, subject to repository and organization package
permissions.
The image repositories follow the existing build output names:

| Component | Image repository |
|---|---|
| MCP | `ghcr.io/<owner>/memory-hub-mcp` |
| Auth | `ghcr.io/<owner>/auth-server` |
| UI | `ghcr.io/<owner>/memoryhub-ui` |
| Migrations | `ghcr.io/<owner>/memoryhub-migrations` |

The upstream OCI chart reference is
`oci://ghcr.io/redhat-ai-americas/charts/memoryhub`. A fork's workflow must
publish test artifacts under the fork owner's namespace, such as
`ghcr.io/owencorriga76`, and must not overwrite the upstream chart defaults.
Because the chart source defaults intentionally point at the upstream image
repositories, a fork-published chart must be installed with image repository
overrides pointing at the fork's three application images, and the migration
helper must use the fork-owned migration image. The fork package is useful for
testing publication, but its defaults are not a substitute for the upstream
release.
Published production packages must be made public if anonymous cluster pulls
are part of the supported install experience.

## Workflow boundary

- Pull requests validate chart metadata, rendering, and version consistency;
  they do not publish artifacts.
- To cut a release, update the chart and three default application image tags, then create
  and push `memoryhub/vX.Y.Z` from a commit on the repository's default branch.
  The publisher builds the three application images and the migration image,
  publishes the OCI chart, verifies that all five packages can be pulled, and
  attaches their digests and the migration helper script to a GitHub release.
- The publisher runs only for `memoryhub/vX.Y.Z` tags whose commit is already
  reachable from that repository's default branch. The publishing job alone
  receives package and release-write permissions.
- `scripts/check_helm_release_contract.py` validates chart metadata during the
  existing chart checks. Its `--release-tag` mode also checks that application
  image tags match the release.
  `--image-owner` checks the GHCR repository owner, allowing fork and upstream
  publication paths to be validated separately.

## Scope boundary

This contract covers the three application images, the migration runner, and
the Helm chart. The migration runner packages and executes the existing core
and auth Alembic migrations, but the chart does not automatically schedule it.
Operators still provision Secrets, run migrations before enabling services,
and manage the OpenShift OAuthClient and optional RHOAI dashboard integration.
The Hugging Face CPU/GPU model-server image settings remain unchanged.

## Verification

- Pull requests run `helm lint`, render Kubernetes and OpenShift configurations
  for CPU and GPU model settings, compare chart resources with the existing
  manifests, check published image defaults, and render custom image repository
  and tag overrides.
- The release publisher checks the tag/version contract, packages the chart,
  pushes the chart and four images, then pulls all five published artifacts
  back before creating the GitHub release.
- After the first release, perform a fresh-cluster acceptance install using
  the OCI chart and GHCR images, with Secrets, ConfigMap, and OAuth
  pre-provisioned. Bootstrap the chart with application workloads disabled,
  run the release-published migration Job, then enable the workloads. Confirm
  the workload image IDs resolve to the published digests, upgrade to a later
  chart version, uninstall, and confirm that PostgreSQL and MinIO PVCs remain
  by default.
- Separately exercise `make helm-install ARGS="--build-images"` in a disposable
  OpenShift environment to confirm the source-build/ImageStream path remains
  available. The publishing workflow does not hold cluster credentials and
  therefore does not perform these cluster-level install, upgrade, or uninstall
  checks automatically.
