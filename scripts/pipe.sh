#!/usr/bin/env bash
# Bitbucket pipe entry point, the ENTRYPOINT of ghcr.io/rfabric/cli (pipe.yml): in the clone
# directory, fetches the Git Large File Storage content the commit tracks, then runs
# `rfabric ci` (plan, build and submit in one step) as the container's first process, so a
# stopped step's signal reaches the CLI. Bitbucket cannot prove which steps a pipeline ran:
# rFabric marks the step's builds unproven until its own builder builds the commit (CI.md).
set -euo pipefail

cd "${BITBUCKET_CLONE_DIR:-$PWD}"
if [[ -n $(git lfs ls-files --name-only) ]]; then
  git lfs pull
fi
exec rfabric ci
