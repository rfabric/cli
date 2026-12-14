#!/usr/bin/env bash
# Checks that need no stack (`mise run test`): the release line promotion (scripts/promote.sh)
# against a local git origin and a simulated registry; the version stamping
# (scripts/set-version.sh) of every pinned copy; and the trust boundary of the CI files: on
# GitHub (.github/workflows/ci.yml) and GitLab (templates/rfabric.yml) every job that runs
# `rfabric ci` holds an identity (plan and submit for rFabric, build for the registry sign-in),
# only submit runs in a GitHub environment, the constant GitHub caller in CI.md grants exactly
# the permissions those jobs ask for, and no CI file takes an input, a client id or a secret.
# Needs git, jq and yq (mise.toml).
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

say() { printf '\n== %s\n' "$*"; }
check() { # check <description> <command...>
  if "${@:2}"; then echo "PASS $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}
equal() { [[ $1 == "$2" ]]; }

# ------------------------------------------------------------------------------------------
say "promote.sh: the stable patches of a line"
# shellcheck source=../scripts/promote.sh
patches() { (source "$root/scripts/promote.sh" && printf '%s\n' "${@:2}" | stable_patches "$1" | paste -sd ' ' -); }
check "numeric patch order, newest first" equal "$(patches 0.1 v0.1.9 v0.1.11 v0.1.10)" "v0.1.11 v0.1.10 v0.1.9"
check "ref names" equal "$(patches 0.1 refs/tags/v0.1.2 refs/tags/v0.1.10)" "v0.1.10 v0.1.2"
check "prereleases, the floating tag and other lines ignored" equal \
  "$(patches 0.1 v0.1.3 v0.1.4-rc.1 v0.1 v0.10.7 v1.1.9 v0.2.0)" v0.1.3
check "no release of the line" equal "$(patches 0.3 v0.1.3 v0.2.0)" ""

say "promote.sh: overlapping releases, a cancelled promotion"
# origin: a bare repository with release v0.1.9 (v0.1 points at it); its pre-receive hook logs
# each push and refuses every push while $work/refuse exists. The registry: one file per image
# tag under $work/registry holding its digest; every read fails while $work/registry/down exists.
git init -q --bare "$work/origin.git"
printf '#!/usr/bin/env bash\ncat >> "%s/pushes.log"\n[[ ! -e "%s/refuse" ]]\n' "$work" "$work" \
  > "$work/origin.git/hooks/pre-receive"
chmod +x "$work/origin.git/hooks/pre-receive"
git init -q "$work/clone"
git -C "$work/clone" remote add origin "$work/origin.git"
# release <version> [annotated]: a commit tagged v<version>, pushed; prints the commit.
release() {
  git -C "$work/clone" -c user.email=ci@example.com -c user.name=ci commit -q --allow-empty -m "$1"
  if [[ -n ${2:-} ]]; then
    git -C "$work/clone" -c user.email=ci@example.com -c user.name=ci tag -a -m "v$1" "v$1"
  else
    git -C "$work/clone" tag "v$1"
  fi
  git -C "$work/clone" push -q origin HEAD:refs/heads/main "refs/tags/v$1"
  git -C "$work/clone" rev-parse HEAD
}
mkdir -p "$work/registry" "$work/bin"
publish() { printf 'sha256:%s' "$1" > "$work/registry/$1"; }
cat > "$work/bin/docker" << 'EOF'
#!/usr/bin/env bash
# docker buildx imagetools inspect --format <format> <image> | create --tag <image> <image>
[[ ! -e $REGISTRY/down ]] || { echo "ERROR: registry unreachable" >&2; exit 1; }
case $3 in
  inspect) cat "$REGISTRY/${6##*:}" 2> /dev/null || { echo "ERROR: $6: not found" >&2; exit 1; } ;;
  create) printf '%s\n' "$*" >> "$REGISTRY/../docker.log" && cp "$REGISTRY/${6##*:}" "$REGISTRY/${5##*:}" ;;
esac
EOF
chmod +x "$work/bin/docker"
: > "$work/docker.log"
c9=$(release 0.1.9)
# v0.1 points at 0.1.9 as an annotated tag, as a tag made by hand may be.
git -C "$work/clone" -c user.email=ci@example.com -c user.name=ci tag -a -m v0.1 v0.1 "$c9"
git -C "$work/clone" push -q origin refs/tags/v0.1
publish 0.1.9
cp "$work/registry/0.1.9" "$work/registry/0.1"
# The job's clone: a shallow checkout of one release, without the other tags.
git clone -q --depth 1 --branch v0.1.9 "file://$work/origin.git" "$work/job" 2> /dev/null
promote() { (cd "$work/job" && PATH="$work/bin:$PATH" REGISTRY="$work/registry" IMAGE=registry.example/cli "$root/scripts/promote.sh" "$1"); }
floating() { git -C "$work/origin.git" rev-parse "v0.1^{commit}"; }
image() { cat "$work/registry/0.1"; }
lines() { wc -l < "$1" | tr -d ' '; }

: > "$work/pushes.log"
promote 0.1.9 > /dev/null 2>&1
check "an annotated v0.1 already at the release: exits 0" equal "$?" 0
check "it pushes nothing" equal "$(lines "$work/pushes.log")" 0
check "it copies no image" equal "$(lines "$work/docker.log")" 0
# Three overlapping releases, tagged before any promotion runs; v0.1.11 annotated, as a tag may be.
c11=$(release 0.1.11 annotated)
release 0.1.12 > /dev/null
c13=$(release 0.1.13)
publish 0.1.11
promote 0.1.11 > "$work/promote-11.log" 2>&1
check "0.1.11 done first, 0.1.12 and 0.1.13 still building: exits 0" equal "$?" 0
check "it moves the git tag to 0.1.11" equal "$(floating)" "$c11"
check "it moves the image tag to 0.1.11" equal "$(image)" sha256:0.1.11
publish 0.1.13 # its promotion is cancelled
publish 0.1.12
promote 0.1.12 > "$work/promote-12.log" 2>&1
check "the 0.1.12 run exits 0" equal "$?" 0
check "it moves the git tag to 0.1.13" equal "$(floating)" "$c13"
check "it moves the image tag to 0.1.13" equal "$(image)" sha256:0.1.13
check "it says so" grep -qx "v0.1 and registry.example/cli:0.1 point at 0.1.13" "$work/promote-12.log"
check "release tags untouched" equal "$(git -C "$work/origin.git" rev-parse "v0.1.11^{commit}")" "$c11"
pushes=$(lines "$work/pushes.log") creates=$(lines "$work/docker.log")
promote 0.1.12 > /dev/null 2>&1
check "a promotion with both references in place exits 0" equal "$?" 0
check "it pushes nothing" equal "$(lines "$work/pushes.log")" "$pushes"
check "it copies no image" equal "$(lines "$work/docker.log")" "$creates"

say "promote.sh: a refused git push, a registry error"
c14=$(release 0.1.14)
publish 0.1.14
touch "$work/refuse"
promote 0.1.14 > /dev/null 2>&1
check "a refused git push fails" equal "$?" 1
check "it leaves the git tag" equal "$(floating)" "$c13"
check "it leaves the image tag" equal "$(image)" sha256:0.1.13
rm "$work/refuse"
promote 0.1.14 > /dev/null 2>&1
check "the re-run exits 0" equal "$?" 0
check "it moves both references" equal "$(floating) $(image)" "$c14 sha256:0.1.14"
release 0.1.15 > /dev/null # its image is never published
promote 0.1.15 > "$work/promote-15.log" 2>&1
check "the release's own image unreadable, the older v0.1 target's readable: fails" equal "$?" 1
check "it moves neither reference" equal "$(floating) $(image)" "$c14 sha256:0.1.14"
check "it says why" grep -qF "the image registry.example/cli:0.1.15 of this release cannot be read" "$work/promote-15.log"
touch "$work/registry/down"
promote 0.1.13 > "$work/promote-down.log" 2>&1
check "an older release, an unreadable registry: fails" equal "$?" 1
check "it moves neither reference back" equal "$(floating) $(image)" "$c14 sha256:0.1.14"
check "it says why" grep -qF "v0.1 points at v0.1.14, whose image registry.example/cli:0.1.14 cannot be read" "$work/promote-down.log"
rm "$work/registry/down"
promote 0.1 > /dev/null 2>&1
check "an argument that is not <major>.<minor>.<patch> exits 2" equal "$?" 2

# ------------------------------------------------------------------------------------------
say "set-version.sh: every pinned copy follows VERSION"
# pins <root>: VERSION, then the version each pinned copy names.
pins() {
  printf '%s %s %s %s' "$(cat "$1/VERSION")" \
    "$(yq '.env.RFABRIC_CLI_VERSION' "$1/.github/workflows/ci.yml")" \
    "$(yq '.".rfabric-ci".image.name | sub("^ghcr\.io/rfabric/cli:", "")' "$1/templates/rfabric.yml")" \
    "$(yq '.image | sub("^ghcr\.io/rfabric/cli:", "")' "$1/pipe.yml")"
}
version=$(cat "$root/VERSION")
check "this release: every copy names VERSION" equal "$(pins "$root")" "$version $version $version $version"
stamped="$work/stamped"
mkdir -p "$stamped/scripts" "$stamped/templates" "$stamped/.github/workflows"
cp "$root/VERSION" "$root/pipe.yml" "$stamped/"
cp "$root/scripts/set-version.sh" "$stamped/scripts/"
cp "$root/templates/rfabric.yml" "$stamped/templates/"
cp "$root/.github/workflows/ci.yml" "$stamped/.github/workflows/"
bash "$stamped/scripts/set-version.sh" 9.8.7
check "set-version.sh 9.8.7 exits 0" equal "$?" 0
check "it stamps every copy" equal "$(pins "$stamped")" "9.8.7 9.8.7 9.8.7 9.8.7"
bash "$stamped/scripts/set-version.sh" v9.8.8 2> /dev/null
check "a version that is not <major>.<minor>.<patch> exits 2" equal "$?" 2

# ------------------------------------------------------------------------------------------
say "ci.yml: an identity in every job that runs the CLI, an environment for submit only"
workflow="$root/.github/workflows/ci.yml"
# workflow <yq expression>: its value in ci.yml, as compact JSON.
workflow() { yq -o=json -I=0 "$1" "$workflow"; }
check "called without inputs or secrets" equal "$(workflow '.on.workflow_call')" null
check "no permission for the workflow as a whole" equal "$(workflow '.permissions')" '{}'
check "every job states its own permissions" equal \
  "$(workflow '[.jobs | to_entries[] | select(.value | has("permissions") | not) | .key]')" '[]'
# `rfabric ci plan|build|submit` each stop without an identity token (exit code 5).
check "the jobs that run rfabric ci: plan, build, submit" equal \
  "$(workflow '[.jobs | to_entries[] | select([.value.steps[].run // ""] | join("\n") | test("rfabric ci ")) | .key]')" \
  '["plan","build","submit"]'
check "an identity token for exactly the jobs that run rfabric ci" equal \
  "$(workflow '[.jobs | to_entries[] | select(.value.permissions["id-token"] == "write") | .key]')" '["plan","build","submit"]'
check "build: read the repository, an identity for the registry sign-in, push packages" equal \
  "$(workflow '.jobs.build.permissions')" '{"contents":"read","id-token":"write","packages":"write"}'
check "a GitHub environment for submit only" equal \
  "$(workflow '[.jobs | to_entries[] | select(.value | has("environment")) | .key]')" '["submit"]'
# download-artifact extracts a single matching artifact into its path and several into one
# directory each: submit must read every leg's build file however many legs ran.
# shellcheck disable=SC2016 # the expected text is the literal expression
check "each build leg uploads a file named after its leg" equal \
  "$(workflow '.jobs.build.steps[] | select(.uses // "" | test("upload-artifact")) | .with.path')" \
  '"${{ runner.temp }}/rfabric-build-${{ strategy.job-index }}.json"'
check "submit downloads the builds into one directory" equal \
  "$(workflow '.jobs.submit.steps[] | select(.uses // "" | test("download-artifact")) | .with["merge-multiple"]')" true
check "submit reads the files the legs upload" equal \
  "$(workflow '.jobs.submit.steps[] | select(.name == "Submit") | .run' | jq -r . | grep -c 'builds/rfabric-build-\*\.json')" 1
# A repository connected in another rFabric environment names it in its Actions variable.
# shellcheck disable=SC2016 # the expected text is the literal expression
check "the caller's Actions variable RFABRIC_PROFILE chooses the environment" equal \
  "$(workflow '.env.RFABRIC_PROFILE')" '"${{ vars.RFABRIC_PROFILE }}"'

# ------------------------------------------------------------------------------------------
say "CI.md: the constant GitHub caller grants what ci.yml's jobs ask for"
# A called workflow can only narrow its caller's permissions: a job asking for one the caller
# lacks stops GitHub from starting the run. The caller is the file `rfabric init` writes, shown in
# CI.md under "GitHub Actions, `.github/workflows/rfabric.yml`:".
caller="$work/caller.yml"
awk '/^GitHub Actions, `\.github\/workflows\/rfabric\.yml`:$/ {found = 1; next}
  found && /^```yaml$/ {inside = 1; next}
  inside && /^```$/ {exit}
  inside {print}' "$root/CI.md" > "$caller"
check "the caller is 12 lines" equal "$(wc -l < "$caller" | tr -d ' ')" 12
check "it calls rFabric's workflow at v0.1" equal \
  "$(yq '.jobs.rfabric.uses' "$caller")" rfabric/cli/.github/workflows/ci.yml@v0.1
# The highest level (read < write) any job of ci.yml asks for, per permission.
needed=$(workflow '[.jobs[].permissions]' | jq -c '{"read": 1, "write": 2} as $rank
  | [.[] | to_entries[]] | group_by(.key) | map(max_by($rank[.value])) | from_entries')
check "it grants exactly what the jobs ask for (jobs: $needed)" equal \
  "$(yq -o=json -I=0 '.permissions' "$caller" | jq -cS .)" "$(jq -cS . <<< "$needed")"

# ------------------------------------------------------------------------------------------
say "templates/rfabric.yml: an identity token in every job that runs the CLI"
template="$root/templates/rfabric.yml"
check "the jobs that run rfabric ci: rfabric-plan, rfabric-build, rfabric-submit" equal \
  "$(yq -o=json -I=0 '[to_entries[] | select(.value | has("script")) | select([.value.script[]] | join("\n") | test("rfabric ci ")) | .key]' "$template")" \
  '["rfabric-plan","rfabric-build","rfabric-submit"]'
check "id_tokens for exactly the jobs that run rfabric ci" equal \
  "$(yq -o=json -I=0 '[to_entries[] | select(.value | has("id_tokens")) | .key]' "$template")" \
  '["rfabric-plan","rfabric-build","rfabric-submit"]'
check "one document, no spec: inputs header" equal "$(yq -N 'document_index' "$template" | sort -u)" 0
check "every identity token carries the audience rfabric" equal \
  "$(yq -o=json -I=0 '[.[] | select(has("id_tokens")) | .id_tokens[].aud] | unique' "$template")" '["rfabric"]'

# ------------------------------------------------------------------------------------------
say "CI.md: the Bitbucket file asks for the audience rfabric"
# The constant files are byte-identical across environments: an audience naming one auth
# service would work only against it.
bitbucket="$work/bitbucket-pipelines.yml"
awk '/^Bitbucket Pipelines, `bitbucket-pipelines\.yml`:$/ {found = 1; next}
  found && /^```yaml$/ {inside = 1; next}
  inside && /^```$/ {exit}
  inside {print}' "$root/CI.md" > "$bitbucket"
check "the step's oidc audiences are [rfabric]" equal \
  "$(yq -o=json -I=0 '.definitions.steps[0].step.oidc.audiences' "$bitbucket")" '["rfabric"]'
check "no CI file or CI.md names an auth service" equal \
  "$(grep -l 'https://auth' "$workflow" "$template" "$root/pipe.yml" "$root/CI.md" | paste -sd ' ' -)" ""

# ------------------------------------------------------------------------------------------
say "CI files: no input, client id or secret"
ci_files=("$workflow" "$template" "$root/pipe.yml" "$root/scripts/pipe.sh" "$root/Dockerfile")
named=$(grep -liE 'client[-_]?(id|secret)|\$\{\{ *(secrets|inputs)\.|\$\[\[ *inputs' "${ci_files[@]}" | paste -sd ' ' -)
check "no input, secret or client id named (found: ${named:-none})" equal "$named" ""
# shellcheck disable=SC2016 # the expected text is the literal variable reference
check "the Bitbucket step passes the pipe only the repository variable RFABRIC_PROFILE" equal \
  "$(yq -o=json -I=0 '.definitions.steps[0].step.script[0].variables' "$bitbucket")" '{"RFABRIC_PROFILE":"$RFABRIC_PROFILE"}'

echo
if [[ $failures -gt 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
