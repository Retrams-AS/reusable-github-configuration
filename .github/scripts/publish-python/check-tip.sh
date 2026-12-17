#!/usr/bin/env bash
# Proves the default branch is still at BASE, the commit this run built.
#
# One other tip is accepted: the release commit for VERSION on BASE, which an
# earlier attempt of this run landed before failing (a 5xx on the tag, say).
# That attempt already published, so this one resumes: it skips the commit and
# hands the landed commit to commit-and-tag.sh as LANDED.
set -euo pipefail
gh_retry() { bash "$(dirname "$0")/gh-retry.sh" "$@"; }

tip=$(gh_retry api "repos/${REPO}/git/ref/heads/${DEFAULT_BRANCH}" --jq .object.sha)
echo "tip=${BASE}" >> "$GITHUB_OUTPUT"
if [ "$tip" = "$BASE" ]; then
  exit 0
fi

# Our release commit is one commit ahead of BASE, with our message, changing
# exactly pyproject.toml and uv.lock to the bytes this run bumped them to.
expected=$(jq -nc --arg py "$(git hash-object pyproject.toml)" --arg lk "$(git hash-object uv.lock)" \
  '{"pyproject.toml": $py, "uv.lock": $lk}')
ours=$(gh_retry api "repos/${REPO}/compare/${BASE}...${tip}" | jq -r \
  --arg msg "release: v${VERSION} [skip ci]" --argjson want "$expected" '
    .status == "ahead" and .total_commits == 1
    and .commits[0].commit.message == $msg
    and ([.files[] | {key: .filename, value: .sha}] | from_entries) == $want')

if [ "$ours" = "true" ]; then
  echo "::notice::${DEFAULT_BRANCH} is at ${tip:0:7}, the v${VERSION} release commit an earlier attempt landed. Resuming from the tag."
  echo "landed=${tip}" >> "$GITHUB_OUTPUT"
  exit 0
fi
echo "::error::${DEFAULT_BRANCH} moved from ${BASE} to ${tip}. Nothing was published; dispatch a fresh release from the new tip."
exit 1
