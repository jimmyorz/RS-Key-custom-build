#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail
repo=TheMaxMur/RS-Key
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
git init upstream
git -C upstream remote add origin "https://github.com/$repo.git"
git -C upstream fetch --depth 1 --no-tags origin "refs/tags/$tag:refs/tags/$tag"
[[ "$(git -C upstream rev-parse "refs/tags/$tag")" == "$tagsha" ]]
[[ "$(git -C upstream rev-parse "refs/tags/$tag^{commit}")" == "$commit" ]]
git -C upstream checkout --detach "$commit"
printf 'UPSTREAM_TAG=%s\nUPSTREAM_COMMIT=%s\n' "$tag" "$commit" >> "$GITHUB_ENV"
printf 'tag=%s\ncommit=%s\n' "$tag" "$commit" >> "$GITHUB_OUTPUT"
