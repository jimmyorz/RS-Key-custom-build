#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail
repo=RS-Key/RS-Key
if [[ "$REQUESTED_VERSION" == latest ]]; then
  release=$(gh api "repos/$repo/releases/latest")
else
  [[ "$REQUESTED_VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
  release=$(gh api "repos/$repo/releases/tags/$REQUESTED_VERSION")
fi
tag=$(jq -er 'select(.draft == false and .prerelease == false) | .tag_name' <<<"$release")
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
ref=$(gh api "repos/$repo/git/ref/tags/$tag")
tagsha=$(jq -er 'select(.object.type == "tag") | .object.sha' <<<"$ref")
signed=$(gh api "repos/$repo/git/tags/$tagsha")
commit=$(jq -er --arg tag "$tag" 'select(.tag == $tag and .verification.verified == true and .object.type == "commit") | .object.sha' <<<"$signed")
[[ "$commit" =~ ^[0-9a-f]{40}$ ]]
if [[ -n "${EXPECTED_COMMIT:-}" ]]; then
  [[ "$commit" == "$EXPECTED_COMMIT" && "$tagsha" == "$EXPECTED_TAG_SHA" ]] || {
    echo "Upstream tag changed after version selection" >&2
    exit 1
  }
fi
printf 'tag=%s\ncommit=%s\ntag_sha=%s\n' "$tag" "$commit" "$tagsha" >> "$GITHUB_OUTPUT"
if [[ "${RESOLVE_ONLY:-false}" == true ]]; then exit 0; fi
git init upstream
git -C upstream remote add origin "https://github.com/$repo.git"
git -C upstream fetch --depth 1 --no-tags origin "refs/tags/$tag:refs/tags/$tag"
[[ "$(git -C upstream rev-parse "refs/tags/$tag")" == "$tagsha" ]]
[[ "$(git -C upstream rev-parse "refs/tags/$tag^{commit}")" == "$commit" ]]
git -C upstream checkout --detach "$commit"
printf 'UPSTREAM_TAG=%s\nUPSTREAM_COMMIT=%s\n' "$tag" "$commit" >> "$GITHUB_ENV"
