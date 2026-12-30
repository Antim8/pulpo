#!/bin/bash
# Builds, signs and publishes a version: ./release.sh 0.2 "What is new"
# The signing key is in the login keychain as "Pulpo update key".
set -euo pipefail
cd "$(dirname "$0")"
version=${1:-} notes=${2:-}
[[ $version =~ ^[0-9]+(\.[0-9]+)+$ && -n $notes ]] || { echo 'Usage: ./release.sh 0.2 "What is new"' >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first" >&2; exit 1; }
git fetch -q --tags origin main
commit=$(git rev-parse HEAD)
[ "$commit" = "$(git rev-parse origin/main)" ] || { echo "Push to main first" >&2; exit 1; }
VERSION=$version ./build.sh
rm -f build/Pulpo.zip build/Pulpo.zip.sig
ditto -c -k --keepParent build/Pulpo.app build/Pulpo.zip
security find-generic-password -s "Pulpo update key" -w | build/Pulpo.app/Contents/MacOS/Pulpo --sign build/Pulpo.zip
gh release create "v$version" build/Pulpo.zip build/Pulpo.zip.sig --target "$commit" --title "Pulpo $version" --notes "$notes"
git fetch -q --tags
