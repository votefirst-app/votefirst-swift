#!/bin/bash
# Swift Package Manager only resolves a package at the root of its own repository, so swift/ is published into one of its own.
#
# The contents are copied rather than split. `git subtree split` walks this repository's history,
# and every commit that did not touch swift/ keeps its full monorepo tree, so the split branch
# carried 1822 commits, 2.8 GB and the whole private source history into a public repository.
set -euo pipefail

REMOTE=${REMOTE:-https://github.com/votefirst-app/votefirst-swift.git}
MAX_FILE_BYTES=5242880

cd "$(dirname "$0")/../.."

version=${1:-}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: swift/Tools/publish.sh <version>    for example 0.2.0" >&2
    exit 1
fi

# Scoped to what is published and what is checked, because this tree is often shared with another session.
published_paths=(swift static/html/docs_swift_quickstart.html)
if [ -n "$(git status --porcelain -- "${published_paths[@]}")" ]; then
    echo "these have uncommitted changes, and this publishes the commit rather than the tree" >&2
    git status --short -- "${published_paths[@]}" >&2
    exit 1
fi

# A tag is permanent in practice, because Swift Package Manager caches the version it resolved.
if git ls-remote --tags "$REMOTE" "refs/tags/$version" | grep -q .; then
    echo "$version is already tagged on $REMOTE, and a published tag is never moved" >&2
    exit 1
fi

# The snippets say `from:`, so they stay resolvable as long as they never name a version ahead of the tag.
for file in swift/README.md swift/Docs/Setup.md static/html/docs_swift_quickstart.html; do
    documented=$(grep -o 'from: "[0-9]*\.[0-9]*\.[0-9]*"' "$file" | head -1 | grep -o '[0-9]*\.[0-9]*\.[0-9]*')
    if [ -z "$documented" ]; then
        echo "$file names no version to install" >&2
        exit 1
    fi
    if [ "$(printf '%s\n%s' "$documented" "$version" | sort -V | tail -1)" != "$version" ]; then
        echo "$file tells readers to install $documented, which is ahead of $version" >&2
        exit 1
    fi
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/stage"
git archive "HEAD:swift" | tar -x -C "$work/stage"

oversized=$(find "$work/stage" -type f -size +${MAX_FILE_BYTES}c)
if [ -n "$oversized" ]; then
    echo "these files are larger than 5 MB, which a source package never needs:" >&2
    echo "$oversized" >&2
    exit 1
fi

git clone --quiet "$REMOTE" "$work/repo" 2>/dev/null || {
    git init --quiet "$work/repo"
    git -C "$work/repo" remote add origin "$REMOTE"
}
git -C "$work/repo" checkout --quiet -B main

find "$work/repo" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -R "$work/stage/." "$work/repo/"

source_commit=$(git rev-parse --short HEAD)
git -C "$work/repo" add -A
if git -C "$work/repo" diff --cached --quiet; then
    echo "the package is identical to what is already published, so there is nothing to release" >&2
    exit 1
fi

echo "publishing $(find "$work/stage" -type f | wc -l | tr -d ' ') files, $(du -sh "$work/stage" | cut -f1)"
git -C "$work/repo" commit --quiet -m "$version

Built from the VoteFirst monorepo at $source_commit."
git -C "$work/repo" tag "$version"
git -C "$work/repo" push --quiet origin main
git -C "$work/repo" push --quiet origin "$version"

echo
echo "published $version"
echo "  .package(url: \"${REMOTE%.git}\", from: \"$version\")"
