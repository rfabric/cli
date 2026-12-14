# rfabric

The terminal-native interface to the [rFabric](https://rfabric.io) robotics lifecycle platform. Manage data, training, models, releases, deployments, fleets, and operations from the command line.

- Single static binary, ~10ms startup, no runtime dependencies
- linux / macOS / Windows on amd64 + arm64
- Structured output (`json`, `yaml`, `table`, `tsv`, `value`) for scripting
- OAuth device flow for humans; in CI a connected repository signs in with the provider's identity token, no client id and no secret

## Install

```bash
# macOS / Linux (Homebrew)
brew install rfabric/tap/rfabric

# Windows (Scoop)
scoop bucket add rfabric https://github.com/rfabric/scoop
scoop install rfabric

# macOS / Linux (curl)
curl -fsSL https://get.rfabric.io/cli.sh | sh

# Node.js ecosystem
npm install -g @rfabric/cli
```

On Linux with apt-get or dnf (Debian, Ubuntu, Fedora, RHEL), `cli.sh` adds the rFabric package repository <https://linux.rfabric.io> and installs the `rfabric` package, so `sudo apt-get upgrade` / `sudo dnf upgrade` keep it current. Everywhere else it installs the binary from the GitHub Release into `RFABRIC_INSTALL_DIR` (default `/usr/local/bin`), checksum-verified. Binary-only install on any OS: `curl -fsSL https://get.rfabric.io/cli.sh | RFABRIC_INSTALL_DIR=/usr/local/bin sh`.

Pre-release builds are available via `@next` on npm and the `rc` channel (`curl -fsSL https://get.rfabric.io/cli.sh | RFABRIC_CHANNEL=rc sh`).

## Quick start

```bash
rfabric config init     # writes ~/.config/rfabric/config.yaml with local/dev/staging/production profiles
rfabric auth login      # OAuth device flow
rfabric data ls         # list datasets
rfabric --help          # full command tree
```

Every command supports `--help`, `--output {json,yaml,table,tsv,value}`, and `--profile {local,dev,staging,production}`.

## CI/CD

`rfabric init` writes one CI file, constant but for the repository's default branch it runs on: GitHub Actions calls rFabric's reusable workflow `rfabric/cli/.github/workflows/ci.yml@v0.1`, GitLab CI includes `https://raw.githubusercontent.com/rfabric/cli/v0.1/templates/rfabric.yml`, Bitbucket Pipelines runs the pipe `docker://ghcr.io/rfabric/cli:0.1`; any other CI system runs `rfabric ci` with a service credential. The three files take no inputs, no client ids and no secrets: the CLI exchanges the provider's identity token, issued for the audience `rfabric` in every environment, and rFabric finds the connected repository by the token's issuer and repository id. The jobs act on production; a repository connected in another environment sets the CI variable `RFABRIC_PROFILE` to its profile (`dev`, `staging`), which `rfabric init` names when the active profile is not production. The pipeline builds what changed and submits; rFabric writes the result to the pull request. [CI.md](https://github.com/rfabric/cli/blob/main/CI.md) describes each job.

### `rfabric init`

`rfabric init` writes `rfabric.yaml` and the CI file of a repository, then links to Connect repository in the app for the configured workspace (`--workspace` names another), with the repository filled in when the origin remote is on GitHub. In an empty folder, or with `--starter <kind>`, it writes the starter of one kind (at a terminal without `--starter` it asks which, otherwise `policy`): `policy` (the put-away policy in `policy/`, a `Policy` class registered under `rfabric_policy.policies`, with the robot's embodiment, the scene for `--adapter` (`mujoco`, `gazebo` or `isaac-sim`) and its simulation evaluation), `simulation` (the same, plus a simulation program in `simulation/` the evaluation runs on), `training` (a training command in `training/`) or `enrichment` (an enrichment method in `enrichment/`, registered under `rfabric_enrichment.methods`); each with `rfabric.yaml`, a README and the CI file. Every starter Dockerfile builds `FROM` the platform image of its kind, which rFabric passes to the build as `RFABRIC_POLICY_IMAGE`, `RFABRIC_SIMULATION_<ADAPTER>_IMAGE`, `RFABRIC_TRAINING_IMAGE` or `RFABRIC_ENRICHMENT_IMAGE`, and installs nothing of rFabric from elsewhere. In a folder with files it lists the folders with a Dockerfile, the robot descriptions (URDF, xacro, MJCF, OpenUSD) and the scenes it finds, then asks what you want first. "Check my policy in simulation on every pull request" (the answer without a terminal) writes the policy built from the policy's folder and the robot model of its description; it never picks between two candidates: at a terminal it asks, otherwise it stops and names them with the flag that chooses (`--build`, `--robot-description`). It then offers a new evaluation of the policy in five questions: what the robot does (`--instruction`), in which scene (`--scene`: a scene file of the repository, or a scene published in the workspace by `name` or `name@version`), what observable event means success (`--success '<thing> <other thing> <metres>'`), what is unacceptable even once (`--never`, same form), and how many cases (`--vary name=v1,v2` per variable, `--seeds` as a count `20`, a list `1,5,9` or a range `101-110`), plus how long the robot has in each case (`--within`) and the share that must succeed (`--gate`); it shows the cases and the gate and has rFabric check the entry before writing it. "Train on my data" (`--train`) writes a training built from the trainer's folder with its `--command`, the workspace's `--datasets` by name, `--gpu` and `--limit`. "Publish an enrichment method" (`--enrichment`) writes one entry per method the folder's Python project declares. "Bring this workspace's existing definitions into Git" (`--from-workspace`, `--evaluation <name>` for one evaluation and its robot model) writes the workspace's definitions as `rfabric.yaml` in the folder that manages them, with their embodiment files, downloads every scene, object and robot description verified against its content hash, and lists the definitions `rfabric.yaml` cannot state with the reason. The CI file is that of the provider the origin remote is on (`--ci github|gitlab|bitbucket` names another) and holds no inputs, client id or secret. It runs on the repository's default branch: the connected repository's, else the branch the origin remote's HEAD names, else the checked-out branch; init prints the branch and where it was read. An existing GitLab or Bitbucket pipeline file is never replaced: `rfabric init` adds the include and, to a `stages:` list without it, the stage `test` rFabric's jobs run on, or the step and its three triggers, and prints the diff. Nothing else that exists is replaced without `--force`; `--output json` prints what was found, the default branch, the files written, the pipeline change, what was omitted and the link.

### `rfabric check`

`rfabric check` sends the folder's `rfabric.yaml` (`--path` names another folder) to the platform as a preview, with every YAML file it names and the content hash of every robot description, scene and object (a folder is packed first); folders under `build` are checked to exist and never sent; a weights folder is packed and hashed. In the checkout of a connected repository the preview names it, so what this definition directory published reads as its own and what another definition directory manages is named by its file. It prints `rfabric.yaml  valid` or the number of problems, each problem as `<file>:<line>:<column>  <field>: <message>` (a path that does not exist is found on disk and reported the same way), each entry with what it creates or changes, the entries the file no longer holds with what uses them, and the checks that wait for asset content. It then prints what each event runs: on a pull request, on merge, nightly, weekly and on new data, each step with its cases, episode counts and splits, and the compute a training or an enrichment batch asks for, marked as an estimate, with the limit enforced; "Never automatic" lists what only a protected tag or someone running it starts. `--expand` prints every entity an entry becomes with every default written out, and each evaluation's number of cases. `--output json` prints the result. It writes nothing; the exit code is 3 when the file has problems.

### `rfabric run`

`rfabric run <section> <name>` runs one entry of the folder's `rfabric.yaml` (`--path` names another folder) as a pull request would, from the working tree as git would commit it (untracked files included; `.git` and what git ignores not): `evaluation` builds the images it needs (the policies it runs on, the training of their weights, the simulation it names) and runs; `training` builds its training image (and the policies whose weights it gives) and trains; `dataset` builds nothing and freezes a version; `deployment` builds its policy (and the training of its weights) and requests the deployment, which starts once the policy's required evaluations passed on it; `enrichment` builds nothing and runs the method registered in the workspace on the workspace's episodes (`--query` or `--dataset` narrow them; `--dataset` takes a dataset by its name, as `rfabric.yaml` names it, or its id). rFabric's plan names the images the entry needs; each is built only where rFabric holds no proven build of it, for the platform rFabric's plan names, with the build argument naming the platform image of its kind, and pushed to the connected repository's registry. Each image is pushed as `<image>:<buildTag>`, the build tag the plan answers. For every registry the build pulls from or pushes to, the CLI asks rFabric for a registry sign-in (one per registry), held in a Docker config of its own that is deleted after the build; where rFabric issues none (a customer registry), your own registry login (`docker login`) serves. The build runs in two steps, so a long build never outlives a sign-in: the build with sign-ins for its platform images, then the same build again from its cache and the push, with sign-ins requested once the build ended. When rFabric answers that its platform images changed after the plan, `rfabric run` and `rfabric ci` plan again and build against them; `rfabric ci submit` stops and the pipeline is run again. A build secret is read from the environment variable of its name; `rfabric run`, `rfabric ci build` and `rfabric ci` refuse a secret named after a variable that carries a CI identity or an rFabric credential (`ACTIONS_ID_TOKEN_REQUEST_URL`, `ACTIONS_ID_TOKEN_REQUEST_TOKEN`, `RFABRIC_ID_TOKEN`, `BITBUCKET_STEP_OIDC_TOKEN`, `RFABRIC_CLIENT_SECRET`, `RFABRIC_ACCESS_TOKEN`, `RFABRIC_ROBOT_TOKEN`) and run docker without those variables. A platform image or registry only on this machine (a local stack's platform images and registry) needs a builder of the docker driver, which a docker-container builder is not: the run then builds with the active Docker context's builder, else it stops naming the fix, `BUILDX_BUILDER=<builder of the docker driver>`. The run starts in the repository the origin remote names (`--integration-connection` names another). Its results are unproven: they satisfy no required check. An identical training run is answered with the one that finished; `--again` starts a new one. A dataset or enrichment run shows the episode count (an enrichment also its estimated cost per episode and the cost ceiling) and asks first; `--confirm` answers. `--wait` follows the run until it ends or waits for a person; `--output json` prints the workflow execution with its status, `proven`, training runs and their best checkpoint, artifacts, dataset versions, deployments and what it waits for. Exit codes: 0 started (with `--wait`: completed or waiting for a person), 3 `rfabric.yaml` has problems found before anything starts (on disk, or in a dataset's preview; code `definition_directory_invalid`), 9 failed (a problem in `rfabric.yaml` found at the submission fails it at once) or cancelled, its error the reason rFabric reports for it, 10 a confirmation refused.

### `rfabric ci`

`rfabric ci` is the CI step of a connected repository: `plan` asks rFabric what the commit builds and where to push it, `build --plan <plan> --folder <folder>` builds one folder for the platform the plan names, with the build arguments naming the platform image of each build's kind, pulled with a registry sign-in it requests from rFabric (signed in as `plan` is, stating the merge request, pull request or tag `plan` states), and pushes each image as `<image>:<buildTag>`, the build tag the plan answers, with the registry sign-ins rFabric issues for what it pulls and pushes (where it issues none, a customer registry, the job's own registry login serves), `submit --plan <plan> --builds <builds>` hashes the recipes again from the commit, reads each digest from the registry (with a registry sign-in from rFabric that pulls exactly those images, where it issues one, else the job's own registry login), submits it with its build tag and the digest the build job reported (a build whose two digests differ stays unproven) and uploads the assets rFabric asks for. Without a subcommand it runs all three in one job. A problem in an `rfabric.yaml` found on disk (a path that names nothing, a folder asset whose links leave it) stops `plan`, `submit` and the one-job run with exit code 3 and the code `definition_directory_invalid` before anything is sent. Every step reads the commit the event names from the repository's git objects, so a pull request pipeline that checks out a merge still builds and submits that commit. A tag's submit job runs in the GitHub environment the plan names (`rfabric-training`, `rfabric-deployment`); a tag that matches both a training and a deployment is refused, naming both. On any other CI system `rfabric ci` signs in with a service credential an administrator creates for it (`RFABRIC_CLIENT_ID` with `RFABRIC_CLIENT_SECRET`, or with `RFABRIC_ID_TOKEN` where the credential trusts the system's identity token), names the connected repository (`--integration-connection`, else the one the repository's URL names) and states its event: a pull request (the number and head commit Jenkins, CircleCI, Buildkite and Azure Pipelines give, else `--pull-request` and `--head-commit`) or a push to the default branch (else `--ref refs/heads/<branch>`). A tag starts nothing there. Its results are unproven: they never satisfy the required check, publish, set a baseline or count as release evidence; without a credential it stops with exit code 5. It signs in with the provider's identity token for the audience `rfabric` and no client id; a job without one (a pull request from a fork) stops with exit code 5 and the check stays pending. A refused sign-in stops with exit code 5 and the code `token_exchange_refused`; its message is rFabric's reason with its code, for example that the job's workflow is not the one rFabric trusts after an edited CI file (`workflow_not_trusted`), and the next step. It never waits for the work.

### `rfabric auth configure-docker`

`rfabric auth configure-docker` lets a plain `docker build` or `docker pull` read rFabric's platform images (`rfabric-policy`, `rfabric-training`, `rfabric-enrichment`, `rfabric-simulation-<adapter>`) with your rFabric sign-in, without `docker login`. It links `docker-credential-rfabric` to the `rfabric` binary (next to it when that folder is on `PATH`, else in the first folder on `PATH` you can write; it prints the link) and names it the credential helper of the distribution registry in the Docker config (`credHelpers`, keeping every other setting). Beside it, in `rfabric-credential-helper.json`, it records the workspace for that registry (`--workspace`, else the configured one). On each pull Docker runs the helper, which requests a short-lived registry sign-in for the platform images of that workspace; no credential is stored. Run it again to sign in for another workspace.

### Authentication

A CI job of your own beside rFabric's, for a step `rfabric.yaml` does not offer, signs in with a service credential an administrator creates for it, with its own permissions; its results are unproven. Create a service credential once, from a workstation. A secretless credential trusts the identity tokens your CI provider issues; pin the repository by its immutable id (`repository_id` on GitHub Actions, `project_id` on GitLab, `repositoryUuid` on Bitbucket Pipelines). A launch credential registers the policy image and runs suites:

```bash
rfabric credential create --name robot-ci --workspace-id wks_... \
  --permission simSuite:launch --permission evaluationJob:launch,cancel \
  --permission artifact:read,create,build --permission model:read,create \
  --trust-issuer https://token.actions.githubusercontent.com \
  --trust-condition repository_id=123456789 --trust-condition ref=refs/heads/main
rfabric credential trust list rf_svc_...     # the trusts and the audience their tokens must carry
rfabric credential trust add rf_svc_... --issuer https://gitlab.com --condition project_id=4242
rfabric credential trust remove rf_svc_... cctr_...
```

In CI set only `RFABRIC_CLIENT_ID`, the client id of the credential that run uses (and `--profile` for an environment other than production; the profiles `local`, `dev`, `staging` and `production` need no config file). The CLI obtains the CI identity token and exchanges it for an access token, renewing it during long waits. Commands use the workspace the credential is scoped to unless `--workspace`, `RFABRIC_WORKSPACE` or the profile names one:

| CI | Identity token |
| --- | --- |
| GitHub Actions | requested for the printed audience; the job needs `permissions: id-token: write` |
| GitLab CI | an `id_tokens:` entry named `RFABRIC_ID_TOKEN` with `aud:` the printed audience |
| Bitbucket Pipelines | `oidc: audiences:` on the step with the printed audience (`BITBUCKET_STEP_OIDC_TOKEN`) |
| any other | `RFABRIC_ID_TOKEN` |

A refused exchange prints rFabric's reason with its code (for example `issuer_not_trusted`) and the next step, with exit code 5 and the code `token_exchange_refused`. A credential with a secret uses `RFABRIC_CLIENT_ID` and `RFABRIC_CLIENT_SECRET`; a refused secret (`invalid_client`) stops the same way and names `rfabric credential rotate`, which issues a new one. Without any sign-in a command stops with exit code 5 and the code `UNAUTHORIZED`, the code rFabric answers a request without valid credentials with.

### `rfabric sim run`

`rfabric sim run <suite>` takes a sim suite id, a slug (its latest published version in the workspace) or `slug@version`. The suite's protocol decides whether the verdict gates. `--preflight` prints the plan, the image checks and every blocker without launching.

In GitHub Actions, GitLab CI, Bitbucket Pipelines, Jenkins, CircleCI, Buildkite and Azure Pipelines the launch records the CI build: repository, commit built, build id, pipeline page, git ref, pull request and its head commit. Each `--ci-*` flag (`--ci-repository`, `--ci-commit`, `--ci-build-id`, `--ci-pipeline-url`, `--ci-ref`, `--ci-pull-request`, `--ci-pull-request-url`, `--ci-head-commit`, `--ci-destination-merged`) overrides its field. Without `--idempotency-key` the launch is keyed on the pipeline run and attempt: a retried step returns the same job, a new attempt launches a new one. `rfabric evaluation-job ls --ci-commit <sha>` and `--ci-head-commit <sha>` find the jobs of a commit.

With `--wait` the command prints the report summary, writes `--junit` and `--markdown` (a scorecard for pull request comments and job summaries), and exits with the verdict; `--wait-timeout` bounds the wait (default `2h`; the job keeps running). With `--output json` the printed report carries `failedCases`: every failed or inconclusive case-side of the report's JUnit document, with its run, cell, scenario, seed and reason. SIGINT or SIGTERM during the wait cancels the job; during the launch it cancels the job when the launch carries an idempotency key (`--idempotency-key`, or the CI default). `rfabric eval run --wait` exits the same way. `rfabric help exit-codes` prints the exit codes.

### `rfabric training run`

`rfabric training run <launch-template> --experiment <exp_id>` launches a training run from a launch template, by id or by its slug in the workspace, and returns once it is launched. `--image <repository>@sha256:<digest>` runs the training image the pipeline built (the template's guardrails must allow the image override); `--code-version <commit>` states the commit it was built from and goes only with `--image`: the CI commit is never taken as the code version. In CI the launch records the CI build and is keyed on the pipeline attempt, the template, the image and the launch body, as `rfabric sim run` keys its launch: a retried step gets the same run, another launch of the same attempt (a matrix leg with other flags) its own; `rfabric training-run ls --ci-commit <sha>`, `--ci-head-commit <sha>` and `--ci-ref <ref>` find the runs of a build. `--replace-previous` first cancels the runs still going that an earlier CI build, or an earlier attempt of this build (a GitHub re-run), of the same repository and ref launched from the template; a run of this build attempt (a retried step) is kept (needs `training:cancel`). `--preview` prints the suggested name, the compute options and the checks, creating nothing.

With `--wait` the command exits 0 only when the run completes: 40 cancelled, 50 failed, 60 when `--wait-timeout` (default `24h`) expires and the run keeps running. SIGINT or SIGTERM during the wait cancels the run. `--markdown` writes a summary (run, status, launch template, image, code version, CI commit, dataset versions, duration, final metrics, and the best checkpoint once waited) for pull request comments and job summaries.

Every launch prints one stderr line `Training run <id> launched from launch template <slug>` and the run's page in the app (`App: <url>`); `--output json` prints the run (`.id`, `.status`, `.appUrl`, and after `--wait` the terminal `.status` and `.bestCheckpoint.id`). `--idempotency-key` keys only the launch request, never the cancels of `--replace-previous` or of an interrupt; the same holds for `rfabric sim run`, `eval run` and `eval test-run`.

### `rfabric artifact-build register`

`rfabric artifact-build register <repository>@sha256:<digest> [--weights <dir|file>] [--model <mdl_id>] [--model-name <name>] [--source-ref <ref>]` turns a built image into a ready `model_release` artifact in one idempotent command: it reads the manifest from the registry (with your Docker login) or, for a reference without a registry host, from the local Docker engine, uploads only what the build lacks and waits until the artifact is ready. The artifact is identified by the model, the image digest and the weights digest: a rerun returns it unchanged. The build attestation records `--source-ref`, else the CI commit, else the image reference.

## rFabric agent

`rfabric agent` starts the rFabric agent: a coding agent in your terminal that does what you may do on rFabric, as you, through the rFabric MCP server of the active profile, and asks you before every change. It has no shell unless you start it with `--with-shell`; its file tools stay inside the directory you start it in, and it moves file bytes only to upload and download URLs that rFabric issued in the session. Start it in a project directory: it refuses your home directory, a filesystem root, the CLI's configuration and cache directories, a directory whose `.env` or `.env.*` sets `OMP_*` or `PI_*` keys, and a directory whose `.omp/tools/` or `.omp/plugins/` holds modules (the agent would run them).

With `--with-shell` the agent can also run shell commands, so it can do the whole task for you. Every command asks first. An approved command runs as you, in your own environment: your signed-in `rfabric` CLI, Docker, cloud CLIs, git and SSH work as in your terminal. It can read any file you can and reach any network, so approve only commands you would run yourself.

```bash
rfabric agent                              # interactive session for the active profile
rfabric agent --print "List my workspaces" # one prompt, no UI; changes are refused
rfabric agent --continue                   # continue the last session; --resume [<id>] reopens one
rfabric agent --with-shell                 # also let the agent run shell commands, each one approved by you
rfabric agent update                       # install the newest agent release
rfabric agent update --version 0.1.0       # install exactly that release, older ones included
```

- The first `rfabric agent` downloads the newest agent release and checks it against its published SHA-256 checksums. The CLI itself does not grow. Once a day `rfabric agent` tells you when a newer release is available; `rfabric agent update` installs it.
- The agent needs no `rfabric auth login`. Until you have signed in, it puts `/mcp reauth rfabric` in its prompt: press Enter and your browser opens to sign in to rFabric and authorize `rFabric agent`.
- You bring your own model provider account: sign in with `/login` inside the agent, or keep the provider's API key (for example `ANTHROPIC_API_KEY`) in your environment.
- Each CLI profile (`--profile`) has its own agent sessions, rFabric sign-in and model provider sign-in. `rfabric doctor` reports the installed agent.

## Coding agents

rFabric runs a remote [Model Context Protocol](https://modelcontextprotocol.io) server at `https://api.rfabric.io/mcp`. On first use your agent opens the browser for you to sign in to rFabric with OAuth and authorize it. Register it with your agent, e.g. `claude mcp add --transport http rfabric https://api.rfabric.io/mcp`.

Its three tools - `search_operations`, `describe_operation` and `call_operation` - reach every rFabric API operation.

Agent skills teach an agent rFabric workflows that span several operations, such as `sim-asset-build` (from a prompt and a robot to reviewed, qualified simulation assets). They live in [rfabric/skills](https://github.com/rfabric/skills), whose plugin `rfabric` gives Claude Code and Codex the skills and the `rfabric` MCP server in one install. The rFabric agent ships with them.

## Documentation

- Full CLI reference: <https://docs.rfabric.io/cli>
- Platform docs: <https://docs.rfabric.io>

## Issues & support

Report bugs and request features in this repo's [issue tracker](https://github.com/rfabric/cli/issues).
