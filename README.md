# reusable-github-configuration

Shared GitHub Actions workflows and composite actions for Retrams-AS repositories —
maintained here once and reused everywhere else.

> **Pinning:** the snippets below use `@main` for brevity. In repos checked by
> zizmor (`unpinned-uses` blanket policy), pin `uses:` references to a commit
> SHA with a comment, e.g. `...@<sha> # main 2026-06`, and bump deliberately.

## Reusable Workflows

### Lint Python (`lint-and-format-python.yml`)
See [Releasing](#releasing) for how to find a SHA.

## What's here

| File                                           | What it does                                                                |
| ---------------------------------------------- | --------------------------------------------------------------------------- |
| `.github/workflows/lint-and-format-python.yml` | Reusable workflow — runs `ruff check` and `ruff format --check` via uv      |
| `.github/workflows/type-check-python.yml`      | Reusable workflow — runs `ty check` via uv                                  |
| `.github/workflows/zizmor.yml`                 | Reusable workflow — scans your Actions YAML for security issues with Zizmor |
| `.github/workflows/actionlint.yml`             | Reusable workflow — lints Actions YAML for correctness (actionlint + shellcheck) |
| `.github/workflows/pr-title-check.yml`         | Reusable workflow — checks each PR title is a valid Conventional Commit     |
| `.github/workflows/dependency-review.yml`      | Reusable workflow — fails a PR that adds a dependency with a high or critical advisory |
| `.github/workflows/commit-trailer-check.yml`   | Reusable workflow — checks AI co-author trailers are well formed                |
| `.github/workflows/lint-and-format-node.yml`   | Reusable workflow — runs `yarn lint` and `yarn format` (ESLint + Prettier)  |
| `.github/workflows/test-node.yml`              | Reusable workflow — runs `yarn test:unit` (Vitest)                          |
| `.github/workflows/e2e-cypress.yml`            | Reusable workflow — runs Cypress e2e (build → preview → wait → run)         |
| `.github/workflows/publish-python-package.yml` | Reusable workflow — bumps, builds and publishes a Python package to pypi.retrams.no |
| `.github/workflows/publish-python-wheels.yml`  | Reusable workflow — the same, for compiled extensions: builds a wheel per platform first |
| `.github/actions/setup-uv`                     | Composite action — installs uv, sets up Python, runs `uv sync`              |
| `.github/actions/setup-node-yarn`              | Composite action — Corepack + Node + `yarn install --immutable`             |
| `.github/actions/openbao-index-token`          | Composite action — exchanges GitHub OIDC for a short-lived pypi.retrams.no token, as an output, `UV_INDEX_*` env vars, or a netrc |

## Reusable workflows

The PR checks below (both Python checks, both Node checks and actionlint) take
an optional `runs-on` input, so a private repo can run them on the org's
self-hosted runners rather than paying for hosted minutes. It is JSON, because
the runners are addressed by runner group, an object a plain string input
can't carry. The default, `'"ubuntu-latest"'`, keeps a caller where it was;
`'{"group":"Self-Hosted"}'` moves it.

### Lint and format (`lint-and-format-python.yml`)

Runs `ruff check` and `ruff format --check` using [uv](https://github.com/astral-sh/uv).

```yaml
jobs:
  lint-and-format:
    # Pin to a released commit SHA. See "Releasing" for how to find the latest.
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/lint-and-format-python.yml@<commit-sha> # <calver>
    with:
      python-version: "3.12" # optional, defaults to "3.10"
      private-index: true    # optional, defaults to false — authenticate to pypi.retrams.no
      bao-ca: ${{ vars.BAO_SCANNER_CA }} # required when private-index is true
      runs-on: '{"group":"Self-Hosted"}' # optional JSON, defaults to '"ubuntu-latest"'
    permissions:
      contents: read
      id-token: write
```

Both scopes are required, whether or not `private-index` is set.

### Type check (`type-check-python.yml`)

Runs `ty check` using [uv](https://github.com/astral-sh/uv). **Dependency
contract:** the caller must have `ty` in a dev dependency group — ty reads the
synced environment to resolve third-party imports, so it cannot be run
standalone.

```yaml
jobs:
  type-check:
    # Pin to a released commit SHA. See "Releasing" for how to find the latest.
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/type-check-python.yml@<commit-sha> # <calver>
    with:
      python-version: "3.12" # optional, defaults to "3.10"
      private-index: true    # optional, defaults to false — authenticate to pypi.retrams.no
      bao-ca: ${{ vars.BAO_SCANNER_CA }} # required when private-index is true
      runs-on: '{"group":"Self-Hosted"}' # optional JSON, defaults to '"ubuntu-latest"'
    permissions:
      contents: read
      id-token: write
```

Both scopes are required, whether or not `private-index` is set.

Compiled extensions (`.so`) are opaque to ty — it cannot introspect one without
a `.pyi` stub, whether or not the extension has been built. Callers importing
one will see `unresolved-import`; building it in this job does not help. Either
commit a stub or scope the rule off those files with `[[tool.ty.overrides]]`.

### Lint and format — Node (`lint-and-format-node.yml`)

Runs `yarn lint` (ESLint) and `yarn format` (Prettier) for Yarn/Corepack
frontends. **Script contract:** the caller's `package.json` must expose `lint`
and `format` scripts.

```yaml
jobs:
  lint-and-format:
    permissions:
      contents: read
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/lint-and-format-node.yml@<commit-sha> # <version>
    with:
      node-version: "20"      # optional, defaults to "20"
      enable-scripts: false   # optional, defaults to false (skips install build scripts)
      runs-on: '{"group":"Self-Hosted"}' # optional JSON, defaults to '"ubuntu-latest"'
```

On a self-hosted runner, Node must already be on the `PATH`: `corepack enable`
runs before `setup-node`.

### Test — Node (`test-node.yml`)

Runs `yarn test:unit` (Vitest). **Script contract:** the caller must expose a
`test:unit` script.

```yaml
jobs:
  unit:
    permissions:
      contents: read
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/test-node.yml@<commit-sha> # <version>
    with:
      node-version: "20"      # optional, defaults to "20"
      enable-scripts: false   # optional, defaults to false (skips install build scripts)
      runs-on: '{"group":"Self-Hosted"}' # optional JSON, defaults to '"ubuntu-latest"'
```

Node must be on a self-hosted runner's `PATH`, as for `lint-and-format-node.yml`.

### E2E — Cypress (`e2e-cypress.yml`)

Builds the app, serves it, waits for it, and runs Cypress specs. **Script
contract:** the `build-command`/`start-command` (defaults `yarn build` /
`yarn preview`) must produce and serve the app at `wait-on`.

```yaml
jobs:
  e2e:
    permissions:
      contents: read
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/e2e-cypress.yml@<commit-sha> # <version>
    with:
      node-version: "20"                   # optional
      build-command: "yarn build"          # optional
      start-command: "yarn preview"        # optional
      wait-on: "http://localhost:4173"     # optional
      wait-on-timeout: 120                 # optional
```

### Build and push image to DOCR (`build-and-push-docr.yml`)

Builds the caller's Dockerfile and (optionally) pushes it to the DigitalOcean
Container Registry tagged with the 7-char commit sha. Callers own the triggers
and path filters; with `push: false` it is a build-only PR check. Pair with a
release flow that promotes sha artifacts to immutable version tags by retagging
(reference implementation: `fot_server`).

**Usage in another repository:**

```yaml
jobs:
  build:
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/build-and-push-docr.yml@main
    with:
      image: registry.digitalocean.com/the-retrams-registry/<service>
      push: ${{ github.event_name != 'pull_request' }}
      private-index: true    # optional, defaults to false
      bao-ca: ${{ vars.BAO_SCANNER_CA }} # required when private-index is true
    permissions:
      contents: read
      id-token: write
    secrets:
      DO_ACCESS_KEY: ${{ secrets.DO_ACCESS_KEY }}
```

With `private-index: true` the build gets a `netrc` BuildKit secret. Consume it on the
dependency-install layer. The secret mounts as uid 0, mode 0400, so that layer must run
before any switch to a non-root `USER`, or the mount needs `uid=`:

```dockerfile
RUN --mount=type=secret,id=netrc,target=/tmp/netrc \
    NETRC=/tmp/netrc uv sync --frozen --no-dev
```

The identical line builds locally with
`docker build --secret id=netrc,src=$HOME/.netrc .`.

`spaces-object` covers the other kind of private dependency: a binary blob the build needs
that has no business in git, such as a vendor SDK. Keep it in Spaces; the runner downloads
the object into the build context before the build, and the Dockerfile `COPY`s it by
basename:

```yaml
    with:
      spaces-object: https://vendor-sdks.fra1.digitaloceanspaces.com/omron-sentech/SentechSDK-1.2.3-Linux64-x64.tgz
    secrets:
      DO_SPACES_ACCESS_KEY_ID: ${{ secrets.DO_SPACES_ACCESS_KEY_ID }}
      DO_SPACES_SECRET_KEY: ${{ secrets.DO_SPACES_SECRET_KEY }}
```

Locally, `aws s3 cp` the same object into the folder and build as usual. Reference
implementation: `rmrs-compose`, `2D-camera/OMRON_SENTECH`.

`SSH_PRIVATE_KEY` covers a private git dependency fetched over SSH. Store the private half of
a read-only deploy key on the dependency repo as a secret and pass it through; the Dockerfile
mounts it with `RUN --mount=type=ssh`. The key must be unencrypted. It is written to a 0600
temp file, handed to BuildKit as `ssh: default=<file>`, and deleted after the build; it is
never a build arg, so it lands in no layer, cache or log. Unset, the build has no SSH. The
Dockerfile must pin GitHub's host keys itself (`known_hosts`) and may use a ref build-arg:

```yaml
    with:
      build-args: RETRAMS_DETECTION_REF=v1.2.3
    secrets:
      DO_ACCESS_KEY: ${{ secrets.DO_ACCESS_KEY }}
      SSH_PRIVATE_KEY: ${{ secrets.RETRAMS_DETECTION_DEPLOY_KEY }}
```

Locally: `docker build --ssh default .` with your agent loaded. Reference implementation:
`rmrs-controller` (`detection_interfaces` from `retrams-detection`).

`build-args` lets one parameterised Dockerfile produce several images, the caller varying
them per matrix entry:

```yaml
    with:
      image: registry.digitalocean.com/the-retrams-registry/dros-motion-planning-moveit-tm2
      build-args: |
        CONFIG_REPO=https://github.com/TechmanRobotInc/tm2_ros2.git
        CONFIG_COMMIT=9c087f6
```

Build args are readable by anyone who can pull the image, so secrets do not go here — use
`private-index` or a BuildKit secret. The gha cache is scoped per image basename, so matrix
entries sharing a Dockerfile do not evict each other. Pull requests read that cache but
write none, so only the default branch's builds fill it. Reference implementation:
`rmrs-compose`, `motion-planning/moveit`, which builds one planner per arm config set.

`image-irrelevant-paths` lets a caller drop its push path filter without paying for
a build on every doc or manifest commit: when every path changed since the parent
commit is in that set, the parent's `<sha7>` artifact is retagged instead. A parent
with no artifact falls back to a normal build. The `sha7` output names whatever the
image ended up tagged with. See "Manifests and image from one revision" below.

### Release (CalVer) (`release_calver.yml`)

Mints a CalVer `YYYY-MM.N` version by retagging the existing `<image>:<sha7>`
artifact (never rebuilds), tagging the commit, and (optionally) cutting a
GitHub Release. Build-once/promote-many; pair with `promote.yml`.

The `version` input is optional. When omitted, the workflow mints it: current
UTC `YYYY-MM`, patch = highest existing `N` for that month + 1 (first release
of a month is `.1`). Re-dispatching on a commit that already carries a CalVer
tag reuses that version instead of minting a new one, so re-runs are safe.
Either way the resolved version is exposed as the `version` **output** — chain
`promote` on it (see below). Pass `version` explicitly only for a deliberate
override.

`create-tag` (default `true`) creates `refs/tags/<version>` at `$GITHUB_SHA`.
Set it `false` when the caller chains `promote` straight after: `promote` lands
its own commit and tags that instead, so the tag names the commit carrying the
version rather than the one before it. See "Manifests and image from one
revision" below for that chain.

See [`.github/consumer-template/`](.github/consumer-template/) for a caller,
whether standalone or chained into `promote`.

### Promote (`promote.yml`)

Bumps `images.newTag` in one overlay by committing straight to the default
branch — that commit is the deploy (Argo CD syncs). Run once per target:
`release_calver` mints a version, `promote` deploys it to dev / prod / a
clinic, each independently. Rollback = revert the bump commit.

The commit is made with the org's dedicated **Release App** (a GitHub App)
that must be installed on the repo and be a **bypass actor** on the default
branch's ruleset. The commit shows as Verified and carries `[skip ci]`, so
build/test/lint don't run on it.

**One-time App setup** (org level, once):

1. Org settings → Developer settings → GitHub Apps → New App (**Release App**).
   Repository permission: **Contents: Read and write**. Nothing else;
   webhook off.
2. Generate a private key; note the App ID.
3. Install the App on each service repo that promotes.
4. In each such repo's default-branch **ruleset**, add the App as a
   **bypass actor**.
5. Store the App ID and PEM as secrets (org-level with repo access, or
   per-repo): `RELEASE_APP_ID`, `RELEASE_APP_PRIVATE_KEY`.

`target` bumps `images.newTag` in that overlay path, for an environment whose
Application tracks the default branch. Set `image` to the full image name and
only the `images[]` entry with that `name` moves; entries for other repos'
images, and entries only renamed onto it with `newName`, keep their tags. A
target without exactly one such entry fails the run. Without `image`, every
`newTag` in the overlay moves. `channel` sets one key in a channels
file (`channel-file`, default `k8s/channels.yaml`) instead, for an environment
whose Application gets its revision from an ApplicationSet reading that file.
The key must already exist — a typo is an error rather than a new key nobody
reads. Set both together to land both pointers in one commit — that's what
`release.yml` in the consumer template does. `tag` creates
`refs/tags/<tag>` at the commit this run produces, and `github-release: true`
cuts a GitHub Release for it.

See [`.github/consumer-template/`](.github/consumer-template/) for a caller,
and "Manifests and image from one revision" below for when to reach for
`channel`.

When the default branch has moved since `$GITHUB_SHA`, `promote` rebuilds its
commit on the new head and retries, up to five times, but only if every commit
in between is another promote's pointer commit (Release App author, `release:
… [skip ci]` message, overlay `kustomization.yaml` or channels-file changes
only). So several promotes off one release, as a per-overlay matrix runs them,
all land. Any other commit in between fails the run: the image was built from
`$GITHUB_SHA`'s tree.

### Hotfix release (`hotfix-release.yml`)

Ships a fix from a `hotfix/<base>` branch (`<base>` is an existing CalVer
tag, e.g. `hotfix/2026-09.1`), dispatched on that branch. Five steps:

1. **check** refuses unless each target (and the channel key, when set) pins
   `<base>` or `<base>.<m>` on the default branch, every commit in
   `<base>..HEAD` is patch-identical to a default-branch commit or carries a
   `git cherry-pick -x` trailer naming one, and no commit touches
   `forbidden-paths`. The trailer is trusted; the PR into `hotfix/**` is the
   review that guards it. It then works out the hotfix version.
2. **build** builds the sha artifact (`build-and-push-docr.yml`).
3. **retag** gives it the hotfix version, never rebuilding.
4. **write**, with a `channel`, commits each target overlay's `newTag` to the
   hotfix branch and tags that commit; without one it tags the built commit.
   Either way it cuts the Release.
5. **write** then moves the default branch: the channel key with a `channel`,
   each target's `newTag` without. That write is the deploy.

After a partial failure, dispatch the workflow again on the hotfix branch (not
GitHub's Re-run, which keeps the original sha). If HEAD already carries the
hotfix tag, build and retag are skipped; otherwise they run again. The tag,
Release and default-branch write are idempotent.

Inputs: `image` and `targets` (space-separated overlay paths) are required.
`channel` (default empty) and `channel-file` (default `k8s/channels.yaml`)
name a channels-file key to pin. `forbidden-paths` lists paths a hotfix must
not touch. `image-irrelevant-paths` and `registry_login` pass through to
build. Secrets: `DO_ACCESS_KEY`, plus `app-id` and `app-private-key` of the
Release App, as for `promote`. The caller grants `contents: read` and
`id-token: write`. See [`.github/consumer-template/hotfix.yml`](.github/consumer-template/hotfix.yml).

### Manifests and image from one revision

An Argo Application that reads manifests from a branch and its image from a
pinned `newTag` takes the two from different commits. Any commit changing a
manifest *and* the code that manifest depends on breaks whichever environment it
reaches first — a probe path moved on trunk 404s against an image released a
month earlier. The workflows above close it, and only together.

**dev — latest on both halves.** Manifests already track the default branch, so
only the image half needs fixing: drop the push path filter so every commit has
an artifact, and let Build pin the sha it just pushed.

**prod — pinned to the CalVer tag.** Release mints the version and retags the
image, then hands over: `promote` writes the prod overlay's `newTag` and the
`prod` key in `k8s/channels.yaml` into one commit, fast-forwards the default
branch onto it, and tags that commit. So the tag is an ancestor of the branch
and its own tree names its own image — neither is true if the two pointers are
written separately or the tag is cut before them. An ApplicationSet in
`digital_ocean_deployment` reads the channels file:

```yaml
# <service>/k8s/channels.yaml — the service owns this
prod: 2026-09.1        # dev has no entry; it tracks master
```

```yaml
# digital_ocean_deployment — written once per service, names no version
generators:
  - git:
      repoURL: …/<service>.git
      revision: HEAD
      files: [{ path: k8s/channels.yaml }]
template:
  spec:
    source:
      targetRevision: '{{.prod}}'
      path: k8s/overlays/prod
```

Nothing writes a version into the infra repo, and `channels.yaml` says in git
which release prod is on.

Copy `build.yml`, `release.yml` and `promote.yml` from
[`.github/consumer-template/`](.github/consumer-template/) into
`.github/workflows/`, then edit the values each file marks: the image ref, the
overlay paths, the channel key, `image-irrelevant-paths`, and the default branch
name in `build.yml`'s `push` trigger.

Three things to get right:

- **`pin-dev` must not run on `pull_request`.** There is no default branch to
  write to, and the job would fail on every PR.
- **List every directory the image genuinely ignores** in
  `image-irrelevant-paths`. Anything missing costs a rebuild, not correctness —
  the check is that *every* changed path is ignorable, so an unlisted directory
  falls through to a real build. The converse is the real trap: listing
  `.github/**` means a commit that only changes build configuration (`platforms`,
  `context`, the pinned workflow sha) retags instead of applying it, and the new
  config lands on the next real build.
- **A bump commit is a pointer, not a version.** `pin-dev` writes a `newTag` and
  nothing else, so it has no artifact and carries `[skip ci]` because there is
  nothing to build — the merge commit beneath it is what the release is *of*.
  `release_calver.yml` resolves back across such commits on its own, so
  dispatching Release at the branch tip is correct even though that tip is
  usually a bump.

### Publish Python package (`publish-python-package.yml`)

Bumps the version from a `major`/`minor`/`patch` choice, builds with `uv`,
publishes to `pypi.retrams.no`, commits the bump, tags it, and cuts a GitHub
Release with the wheel and sdist attached. **CI stores no credential** — the
job's GitHub OIDC token is exchanged with OpenBao for a JWT that expires in
minutes. The published version is exposed as the `version` output.

Publishing happens *before* the repo is written to. A failed publish leaves
nothing to unwind; a publish that succeeds while a later step fails heals on
re-run, because the same bump computes the same version and the upload is
skipped as already-present.

**Three things must line up, and all fail closed in ways that read as a
permissions problem:**

1. The job runs in a GitHub **Environment**, and its name forms half of the OIDC
   subject OpenBao binds (`repo:Retrams-AS/<repo>:environment:<name>`). Default
   `release`. Renaming it breaks publishing.
2. The OIDC **audience** must equal the OpenBao role's `bound_audiences`
   (`package-index`).
3. `bao-ca` must carry the CA that issued OpenBao's listener certificate
   (`vars.BAO_SCANNER_CA`). `bao.retrams.no` is privately issued, so a runner
   trusting only public roots fails the TLS handshake before any auth happens.

**Adding a new publishing repo is an OpenBao change, not just a workflow file.**
The role's `bound_claims.sub` lists each permitted subject; see the platform
runbook `openbao-package-index-auth.md` §6. Writing that role replaces it
wholesale, so read the existing list and extend it.

Uses the same **Release App** as `promote.yml` (see its one-time setup); the App
must be installed on the publishing repo.

**Usage in another repository:**

```yaml
on:
  workflow_dispatch:
    inputs:
      bump:
        description: Which part of the version to increment
        required: true
        type: choice
        options: [patch, minor, major]
        default: patch

permissions: {}

jobs:
  release:
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/publish-python-package.yml@<commit-sha> # <version>
    permissions:
      id-token: write
      contents: read
    with:
      bump: ${{ inputs.bump }}
      bao-ca: ${{ vars.BAO_SCANNER_CA }}
    secrets:
      app-id: ${{ secrets.RELEASE_APP_ID }}
      app-private-key: ${{ secrets.RELEASE_APP_PRIVATE_KEY }}
```

### Publish Python wheels (`publish-python-wheels.yml`)

For packages with a compiled extension. `publish-python-package.yml` builds with
`uv build` on one runner, so it can only produce a wheel for that runner's
platform; this one builds a wheel per platform first, then publishes them
together. Everything after the build — OpenBao token, publish-before-write
ordering, App-token commit, tag guard, Release — is the same, and so are the
[three things that must line up](#publish-python-package-publish-python-packageyml)
above. In particular the job runs in a GitHub Environment named by
`environment` (default `release`), because that name forms half of the OIDC
subject OpenBao binds.

The matrix forces one thing the single-job version does not. The bump has to
happen once and reach every build job, so `prepare` bumps and uploads the
rewritten `pyproject.toml` + `uv.lock`; each build job downloads them over its
checkout. Bumping per job would race and produce wheels that disagree on
version. A guard before publishing rejects any wheel not carrying the computed
version.

**`linux-runner` is a compatibility floor, not a "keep it current" knob.** A
wheel's manylinux tag comes from the glibc of the machine that compiled it, so
building on a newer runner silently raises the minimum glibc and locks out
machines you still deploy to. Pin it to the *oldest* distro you support and move
it only when you drop that distro. `manylinux: off` is deliberate: it keeps the
build on the runner so it can link the distro `-dev` packages from
`linux-apt-packages`, which a manylinux container would not have.

Wheels are self-contained by default — auditwheel vendors the shared libraries
on Linux, and `windows-delvewheel-add-path` does the same for DLLs on Windows.
Leave the latter empty only if consumers are expected to install those DLLs
themselves.

**Usage in another repository:**

```yaml
on:
  workflow_dispatch:
    inputs:
      bump:
        description: Which part of the version to increment
        required: true
        type: choice
        options: [patch, minor, major]
        default: patch

permissions: {}

jobs:
  release:
    uses: Retrams-AS/reusable-github-configuration/.github/workflows/publish-python-wheels.yml@<commit-sha> # <version>
    permissions:
      id-token: write
      contents: read
    with:
      bump: ${{ inputs.bump }}
      bao-ca: ${{ vars.BAO_SCANNER_CA }}
      linux-runner: ubuntu-24.04 # the oldest distro you support
      linux-apt-packages: pkg-config clang libclang-dev libopencv-dev
      linux-maturin-args: --compatibility manylinux_2_39
      build-windows: true
      windows-choco-packages: opencv
      windows-delvewheel-add-path: C:/tools/opencv/build/x64/vc16/bin
    secrets:
      app-id: ${{ secrets.RELEASE_APP_ID }}
      app-private-key: ${{ secrets.RELEASE_APP_PRIVATE_KEY }}
```

### Fast-track classifier (`fast-track.yml`)

Classifies a PR's diff as `fast` or `critical`. A `fast` PR gets an approving review from a
GitHub App and a `fast-track` check run that succeeds; a `critical` one gets a neutral check run
and a comment naming the hunks a human must read. A run that errors fails the check. Anything off
the path map, or under `.github/`, is critical whatever the model says, but the model reads every
PR: on a critical PR its flags, named by the function they sit in, are what the reviewer reads
first, and the comment lists the critical paths it found nothing in.

It reaches the Claude API through workload identity federation, so no API key is stored. The
App's client ID and private key come from OpenBao. Both trust only this workflow at `main` (its
`job_workflow_ref`). Set up once per org:

- A Claude Console federation rule (Workload identity > Connect workload > GitHub Actions) with
  audience `https://api.anthropic.com` and exact claims `job_workflow_ref` =
  `Retrams-AS/reusable-github-configuration/.github/workflows/fast-track.yml@refs/heads/main` and
  `repository_owner` = `Retrams-AS`, targeting a service account in a workspace with a spend limit.
- Org Actions variables `FAST_TRACK_FEDERATION_RULE_ID`, `FAST_TRACK_ANTHROPIC_ORG_ID`,
  `FAST_TRACK_SERVICE_ACCOUNT_ID` and `FAST_TRACK_WORKSPACE_ID`.
- OpenBao `ci/fast-track` with `client_id` and `app_private_key` (platform runbook
  `openbao-fast-track.md`).
- The App installed on **All repositories**, with write access to checks and pull requests and
  read access to contents.
- The `fast-track` org ruleset. The org's rulesets already require one approval; this one adds,
  on every repo's default branch, that the approval must come after the last push. Like the
  org's `Main` ruleset it skips repos tagged `Content-Type=docs` and keeps `Main`'s bypass list:
  `gh api orgs/<owner>/rulesets --input .github/consumer-template/fast-track-ruleset.json`

A repo with no `.github/risk-paths.yaml` is all critical, so nothing is fast until it has one. To
make a repo's PRs eligible, merge a `.github/risk-paths.yaml` before the first PR to classify. It is
read from the PR's base commit, which must be on the default branch:

```yaml
fast:                  # globs a PR may touch and stay fast
  - "src/components/**"
critical:              # optional; carves paths back out of `fast`
  - "src/components/arm/**"
audit-rate: 5          # optional; 1 in N PRs is sampled, default 5
critical-symbols:      # optional; inside a fast file, only these functions are held
  - "src/views/ScanView.vue::onSubmit"
  - "src/stores/**::save*"
```

`critical-symbols` entries are `<path glob>::<function name glob>`, the name as the tree-sitter
AST gives it (`Class.method`, a callback by the variable it is assigned to, a test by its title).
A change whose innermost enclosing function is named, before or after the change, holds the PR;
the rest of the file stays on the fast lane. An outer function is named for its own code, so a
fast helper nested in it is not held. A file the parser can't read is held whole. Any other top-level key is an
error, so a map can't name a rule CI does not enforce.

The `fast-track-audit` label is created the first time a PR is sampled.

Nothing else goes in the repo. Run it here, on `main`, naming the PR:

```bash
gh workflow run fast-track.yml -R Retrams-AS/reusable-github-configuration -f repo=<name> -f pr=<number>
```

It refuses to run on any other ref: OpenBao and the federation rule bind this file at `main`, so a
run from an unmerged branch could get neither the App key nor a Claude token.

### Zizmor (`zizmor.yml`)

Statically analyses GitHub Actions workflows for security problems with Zizmor.

Don't copy this workflow into every repo. It is enforced org-wide. One copy to maintain; Rulesets govern the rest.

**If we upgrade to GitHub Advanced Security, we need to update and extend the workflow to upload results to security overview.**

### Dependency review (`dependency-review.yml`)

Fails a PR that adds or changes a dependency with a high or critical advisory, using
`actions/dependency-review-action`. It only looks at the PR's own dependency changes, so a repo with
open Dependabot alerts can still merge PRs that don't touch them. Licence checks are off.

Like Zizmor, it's required org-wide through a Ruleset, so don't copy it into repos. The rules are in
ADR 0017 in `Retrams-AS/Documentation`.

### actionlint (`actionlint.yml`)

Correctness linting for Actions YAML — undefined contexts, malformed expressions,
bad `needs:` references, and shellcheck findings inside `run:` blocks. The security
counterpart is `zizmor.yml`. Runs on this repo's own pushes and PRs; callable from
another repo with `uses:`, which can pass `runs-on`.

Locally:

```bash
uvx --from actionlint-py==1.7.12.24 --with shellcheck-py==0.11.0.1 actionlint -ignore 'property "workflow_(repository|sha)" is not defined'
```

The `-ignore` is required: actionlint does not model the `job` context, so the
`._shared` self-checkout pattern reports a false "property not defined".

CI runs this exact command, shellcheck pin included.

### PR title check (`pr-title-check.yml`)

Fails any PR whose title isn't a valid
[Conventional Commit](https://www.conventionalcommits.org/en/v1.0.0/) — this is what lets
releases read their version straight from PR titles (see [Releasing](#releasing)).

Like Zizmor, keep one copy and require it org-wide via a Ruleset.

### AI co-author trailer check (`commit-trailer-check.yml`)

Fails any PR containing a commit whose `Co-Authored-By` trailer claims Anthropic authorship
but doesn't match the form the `retrams-contributing:git-commit` skill mandates:

```
Co-Authored-By: Claude Code 2.1.235 (Claude Opus 5) <noreply@anthropic.com>
```

Harness, then version, then the model in parentheses. Extra qualifiers inside the parentheses
(`, 1M context`) are accepted; a missing version is not.

It **does not** fail on a missing trailer. Whether a commit was AI-assisted isn't observable
from CI, so failing on absence would only punish human-authored PRs — this enforces the format
so harness and model attribution survives, not the presence of attribution itself. Per-commit
conformance is written to the job summary regardless, so a reviewer can see the split.

Why it exists: that trailer is the only durable record of which harness and model wrote a
change, and it's the signal Claude-usage PR attribution reads. The format had already drifted to
five variants across the org, of which two were correct.

Like Zizmor, keep one copy and require it org-wide via a Ruleset.

## Composite actions

### `docr-login`

The org-standard way to authenticate CI to the DigitalOcean Container Registry:
installs doctl and runs `doctl registry login --expiry-seconds`, which issues
**short-lived** registry credentials. Do **not** use `docker/login-action` with
the raw API token — it stores the long-lived token in the runner's docker
config for the whole job. (`digitalocean/action-doctl` is actively maintained,
not deprecated, and this is the auth flow DigitalOcean's own docs use.)

**Usage in another repository:**

```yaml
steps:
  - uses: Retrams-AS/reusable-github-configuration/.github/actions/docr-login@main
    with:
      token: ${{ secrets.DO_ACCESS_KEY }}
      expiry-seconds: "1200" # optional, defaults to 1200
      image: registry.digitalocean.com/dros-containers/my-image # optional
```

DOCR issues credentials per registry, and every registry shares the
`registry.digitalocean.com` entry in the docker config. With `image` set, the
action runs `doctl registries login <registry>` for that image's registry; without
it, `doctl registry login` covers the account's default registry only. The
reusable workflows pass their `image` input through.

### `setup-uv`

Installs uv, sets up Python, and runs `uv sync`.

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: Retrams-AS/reusable-github-configuration/.github/actions/setup-uv@<commit-sha> # <version>
    with:
      python-version: "3.12" # optional, defaults to "3.10"
```

This action knows nothing about the private index. To install first-party wheels, run
`openbao-index-token` with `uv-index-name` **before** it — the credentials arrive
through the job environment.

### `setup-node-yarn`

Enables Corepack, sets up Node with the Yarn cache, and runs
`yarn install --immutable`. The Node analog of `setup-uv`. Checkout the repo
first (this action does not).

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: Retrams-AS/reusable-github-configuration/.github/actions/setup-node-yarn@<commit-sha> # <version>
    with:
      node-version: "20"      # optional, defaults to "20"
      enable-scripts: "false" # optional, defaults to "false"
```

### `openbao-index-token`

Exchanges the job's GitHub OIDC token for a short-lived JWT accepted by
`pypi.retrams.no`. Two calls, not one: `auth/jwt/login` returns an *opaque*
OpenBao service token the index cannot verify, and its only job is to authorise
`identity/oidc/token`, which mints the RS256 JWT that JWKS verification accepts.

`publish-python-package.yml` uses this for the publish path. For reads, set
`uv-index-name` and the action exports the credentials uv looks for, so `setup-uv`
and any later `uv` command pick them up with no further wiring:

```yaml
jobs:
  install:
    permissions:
      id-token: write
      contents: read # also required — see the note under the Lint example above
    steps:
      - uses: actions/checkout@v7
      - uses: Retrams-AS/reusable-github-configuration/.github/actions/openbao-index-token@<commit-sha> # <version>
        with:
          bao-ca: ${{ vars.BAO_SCANNER_CA }}
          uv-index-name: retrams
      - uses: Retrams-AS/reusable-github-configuration/.github/actions/setup-uv@<commit-sha> # <version>
```

Defaults mint a **read-only** token. Publishing overrides `jwt-role` and
`identity-role`, and its OpenBao role additionally requires the job to run in a GitHub
Environment named `release`. For a Docker build, set `netrc-file` instead of
`uv-index-name` and pass the resulting path to BuildKit as a `netrc` secret. Point
`netrc-file` at a file *under* `${{ runner.temp }}`, e.g. `${{ runner.temp }}/netrc` —
not a path inside the workspace: this is a composite action, so it cannot declare a
`post:` step to clean the file up, and it persists until the job ends — long enough
for a workspace path to be swept into an artifact upload.

Setting `private-index: true` on a caller with no matching `pyproject.toml` entry
fails silently: the credentials are exported but nothing tells uv to use them, so it
resolves against public PyPI instead. The caller sees a "package not found" — or,
worse, a same-named public package installs instead of the real one — with nothing
pointing at the real cause. The `pyproject.toml` needs both a `[[tool.uv.index]]`
entry named `retrams` with `explicit = true` (so a first-party name can never be
silently satisfied from public PyPI) and a `[tool.uv.sources]` entry that routes the
package to it. See the `retrams-package-index` repo's own README for the canonical
snippet.

## Releasing

### Pick the bump

The release takes a **patch / minor / major** dropdown, defaulting to `patch`, applied to the
highest existing `vX.Y.Z` tag.

| Bump      | When                                                                        |
| --------- | --------------------------------------------------------------------------- |
| **major** | A consumer must change something before bumping their pin — a renamed, removed or newly required input, a changed default, or a new permission the caller must grant. |
| **minor** | Backwards-compatible addition, e.g. a new optional input.                   |
| **patch** | Fix that needs nothing from consumers.                                      |

Conventional Commit titles are enforced by `pr-title-check` and generate the changelog. They do
not choose the version.

### Cut a release

**Actions → Release (SemVer) → Run workflow** on `main`, choose the bump, run. It tags the
commit and publishes a **GitHub Release** with an auto-generated changelog; the run summary has
the tag, SHA, and pin lines.

It refuses to run off any branch other than `main`, and fails if the computed tag already
exists. There is no way to force an arbitrary version — push the tag by hand if you need one.
Releases are immutable via GitHub's **Immutable releases** setting.

### Find the hash for a release

From the run summary, or resolve any tag:

```bash
git ls-remote https://github.com/Retrams-AS/reusable-github-configuration <version>
```

Then pin to that SHA, with the tag as a trailing comment: `@<commit-sha> # <version>`.
