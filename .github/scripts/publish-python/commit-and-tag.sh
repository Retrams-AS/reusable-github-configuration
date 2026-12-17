#!/usr/bin/env bash
# Commits the bumped pyproject.toml + uv.lock on BASE as one commit, moves the
# default branch to it and tags it v$VERSION. With LANDED set (see
# check-tip.sh) the commit is already on the branch and only the tag is left.
#
# Every write is safe to repeat after a 5xx: blobs and trees are content
# addressed, a retried commit only orphans the first, and the ref writes check
# where the ref ended up before failing.
set -euo pipefail
gh_retry() { bash "$(dirname "$0")/gh-retry.sh" "$@"; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [ -n "${LANDED:-}" ]; then
  commit=$LANDED
else
  base_tree=$(gh_retry api "repos/${REPO}/git/commits/${BASE}" --jq .tree.sha)

  mk_blob() {
    base64 -w0 "$1" | jq -Rsc '{content: ., encoding: "base64"}' > "$work/blob.json"
    gh_retry api --method POST "repos/${REPO}/git/blobs" --input "$work/blob.json" --jq .sha
  }
  pyproject_blob=$(mk_blob pyproject.toml)
  lock_blob=$(mk_blob uv.lock)

  # gh's -f flag cannot express an array of OBJECTS (tree[][path]=...
  # silently produces the wrong shape), so build the JSON and send it.
  jq -nc --arg base "$base_tree" --arg py "$pyproject_blob" --arg lk "$lock_blob" \
    '{base_tree:$base, tree:[
       {path:"pyproject.toml", mode:"100644", type:"blob", sha:$py},
       {path:"uv.lock",        mode:"100644", type:"blob", sha:$lk}]}' > "$work/tree.json"
  tree=$(gh_retry api --method POST "repos/${REPO}/git/trees" --input "$work/tree.json" --jq .sha)

  # [skip ci]: App-token commits DO trigger workflows, unlike
  # GITHUB_TOKEN ones, and a version bump has nothing for CI to check.
  commit=$(gh_retry api --method POST "repos/${REPO}/git/commits" \
    -f message="release: v${VERSION} [skip ci]" \
    -f tree="$tree" -f "parents[]=${BASE}" --jq .sha)

  # force=false: if anything landed while we were publishing, this is
  # refused rather than dropping that commit. The package IS published;
  # dispatch a fresh release from the new tip.
  if ! gh_retry api --method PATCH "repos/${REPO}/git/refs/heads/${DEFAULT_BRANCH}" \
      -f sha="$commit" -F force=false >/dev/null; then
    tip=$(gh_retry api "repos/${REPO}/git/ref/heads/${DEFAULT_BRANCH}" --jq .object.sha)
    if [ "$tip" != "$commit" ]; then
      echo "::error::Could not move ${DEFAULT_BRANCH} to ${commit}; it is at ${tip}. v${VERSION} is published but untagged."
      exit 1
    fi
  fi
fi

if ! gh_retry api --method POST "repos/${REPO}/git/refs" \
    -f ref="refs/tags/v${VERSION}" -f sha="$commit" >/dev/null; then
  have=$(gh_retry api "repos/${REPO}/git/ref/tags/v${VERSION}" --jq .object.sha 2>/dev/null || true)
  if [ "$have" != "$commit" ]; then
    echo "::error::Could not tag ${commit} as v${VERSION} (the tag is at '${have}'). ${DEFAULT_BRANCH} carries the release commit; re-run this job to tag it."
    exit 1
  fi
fi
echo "commit=${commit}" >> "$GITHUB_OUTPUT"
echo "Tagged \`${commit:0:7}\` as \`v${VERSION}\`." >> "$GITHUB_STEP_SUMMARY"
