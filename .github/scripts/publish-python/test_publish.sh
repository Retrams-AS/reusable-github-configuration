#!/usr/bin/env bash
# Runs check-tip.sh + commit-and-tag.sh as publish-python-*.yml do, against a
# local bare repo behind ../promote/fake_gh.py, with injected 502s.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fails=0
G=(git -c commit.gpgsign=false -c user.name=t -c user.email=t@t)

setup() {
  W=$(mktemp -d); mkdir "$W/bin"
  printf '#!/bin/sh\nexec python3 %q "$@"\n' "$here/../promote/fake_gh.py" > "$W/bin/gh"; chmod +x "$W/bin/gh"
  git init -q --bare -b main "$W/origin"; git clone -q "$W/origin" "$W/w" 2>/dev/null
  printf '[project]\nname = "p"\nversion = "0.3.0"\n' > "$W/w/pyproject.toml"
  printf 'version = 1\n[[package]]\nname = "p"\nversion = "0.3.0"\n' > "$W/w/uv.lock"
  land base
  BASE=$(git -C "$W/w" rev-parse HEAD)
}

# land <message>: commit everything in the work clone and push it to main.
land() { "${G[@]}" -C "$W/w" add -A; "${G[@]}" -C "$W/w" commit -qm "$1"; git -C "$W/w" push -q origin main; }

# faults <line>...: one-shot 502s for the next attempt.
faults() { printf '%s\n' "$@" > "$W/faults"; }

# release: one attempt of the job, from a fresh checkout of BASE bumped to
# 0.4.0. Sets rc.
release() {
  rm -rf "$W/run"; git clone -q "$W/origin" "$W/run" 2>/dev/null; git -C "$W/run" checkout -q "$BASE"
  sed -i 's/0\.3\.0/0.4.0/' "$W/run/pyproject.toml" "$W/run/uv.lock"
  : > "$W/out"
  ( cd "$W/run" && export PATH="$W/bin:$PATH" FAKE_REPO="$W/origin" FAKE_LOGIN="release-app[bot]" \
      FAKE_FAULTS="$W/faults" GH_RETRY_SLEEP=0 REPO=o/r DEFAULT_BRANCH=main VERSION=0.4.0 BASE \
      GITHUB_OUTPUT="$W/out" GITHUB_STEP_SUMMARY=/dev/null
    bash "$here/check-tip.sh" || exit 1
    LANDED=$(sed -n 's/^landed=//p' "$W/out") bash "$here/commit-and-tag.sh" ) > "$W/log" 2>&1
  rc=$?
}

main_sha() { git -C "$W/origin" rev-parse main; }
tag_sha() { git -C "$W/origin" rev-parse -q --verify refs/tags/v0.4.0; }

# released: the attempt passed, main is one commit on BASE carrying 0.4.0, and
# v0.4.0 tags it.
released() {
  [ "$rc" -eq 0 ] && [ "$(main_sha)" = "$(tag_sha)" ] && [ "$(git -C "$W/origin" rev-parse main^)" = "$BASE" ] \
    && git -C "$W/origin" show main:pyproject.toml | grep -q 0.4.0 \
    && [ "$(git -C "$W/origin" log -1 --format=%s main)" = "release: v0.4.0 [skip ci]" ]
}

# refused <log pattern>: the attempt failed, left main where it was and made no tag.
refused() { [ "$rc" -ne 0 ] && [ "$(main_sha)" = "$before" ] && [ -z "$(tag_sha)" ] && grep -q "$1" "$W/log"; }

# check <name> <command...>
check() {
  local name=$1; shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; cat "$W/log"; fails=$((fails+1)); fi
}

setup; release
check clean_release released
rm -rf "$W"

setup; faults 'POST git/refs$ before' 'POST git/blobs before' 'POST git/commits$ after'; release
check transient_502s_are_retried released
rm -rf "$W"

setup; faults 'GET heads/main before' 'POST git/trees before'; release
check reads_are_retried_too released
rm -rf "$W"

setup; faults 'POST git/refs$ after'; release
check tag_that_landed_behind_a_502 released
rm -rf "$W"

setup; faults 'PATCH heads/main after'; release
check branch_move_that_landed_behind_a_502 released
rm -rf "$W"

# The retrams-auth v0.4.0 failure: the tag call keeps failing after main moved.
setup; faults 'POST git/refs$ before' 'POST git/refs$ before' 'POST git/refs$ before' \
  'POST git/refs$ before' 'POST git/refs$ before'
release; landed=$(main_sha)
check persistent_502_fails_untagged test "$rc" -ne 0 -a -z "$(tag_sha)" -a "$landed" != "$BASE"
release
check rerun_resumes_at_the_tag released
check rerun_made_no_second_commit test "$(main_sha)" = "$landed"
check rerun_says_it_resumed grep -q Resuming "$W/log"
rm -rf "$W"

setup; echo x > "$W/w/src.py"; land fix
before=$(main_sha); release
check foreign_commit_refuses refused "moved from"
rm -rf "$W"

# A release commit with the right message but other bytes is not ours.
setup; sed -i 's/0\.3\.0/0.4.0/' "$W/w/pyproject.toml"; land 'release: v0.4.0 [skip ci]'
before=$(main_sha); release
check lookalike_release_commit_refuses refused "moved from"
rm -rf "$W"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
