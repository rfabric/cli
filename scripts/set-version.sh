#!/usr/bin/env bash
# set-version.sh <version>: pins the CI files to rfabric <version> (no leading v): writes
# VERSION and stamps the copies that cannot read VERSION at run time (the CLI version of the
# reusable workflow .github/workflows/ci.yml, the job image of templates/rfabric.yml, the pipe
# image in pipe.yml). cli-src's release workflow runs it before each stable release tag.
set -euo pipefail

version=${1:-}
if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: set-version.sh <major>.<minor>.<patch>" >&2
  exit 2
fi
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# stamp <file> <sed expression> <line the file must then contain>
stamp() {
  sed -E -i.bak "$2" "$1"
  rm "$1.bak"
  if ! grep -qxF -- "$3" "$1"; then
    echo "set-version.sh: could not stamp $1" >&2
    exit 1
  fi
}

printf '%s\n' "$version" > "$root/VERSION"
stamp "$root/.github/workflows/ci.yml" \
  "s#^(  RFABRIC_CLI_VERSION: ).*#\\1\"$version\"#" \
  "  RFABRIC_CLI_VERSION: \"$version\""
stamp "$root/templates/rfabric.yml" \
  "s#^(    name: ghcr\\.io/rfabric/cli:).*#\\1$version#" \
  "    name: ghcr.io/rfabric/cli:$version"
stamp "$root/pipe.yml" \
  "s#^(image: ghcr\\.io/rfabric/cli:).*#\\1$version#" \
  "image: ghcr.io/rfabric/cli:$version"
