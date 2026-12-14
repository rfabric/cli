# rFabric in CI

A repository runs rFabric from one constant CI file that `rfabric init` writes once. The file holds no project facts, so it never changes: what runs, and when, lives in `rfabric.yaml`. Its one repository fact is the default branch it runs on, which `rfabric init` reads from the connected repository, else from the branch the origin remote's HEAD names (the files below show `main`). It takes no inputs, no client id and no secret, and its identity tokens carry the audience `rfabric` in every environment; the CI variable `RFABRIC_PROFILE` chooses the environment (The rFabric environment, below). The pipeline does only what needs the checkout (reads `rfabric.yaml`, builds the folders whose content changed, uploads changed assets, hands the event to rFabric) and then ends; it never waits for training or evaluation. rFabric writes the result to the pull request.

| Provider | The CI file calls | Defined in this repository |
|---|---|---|
| GitHub Actions | rFabric's reusable workflow `rfabric/cli/.github/workflows/ci.yml@v0.1` | `.github/workflows/ci.yml` |
| GitLab CI | the template `templates/rfabric.yml` at tag `v0.1` | `templates/rfabric.yml` |
| Bitbucket Pipelines | the pipe `docker://ghcr.io/rfabric/cli:0.1` | `pipe.yml`, `scripts/pipe.sh`, `Dockerfile` |
| any other CI system | the CLI: install it and run `rfabric ci` | - |

`v0.1` and the image tag `0.1` move together to the newest release of 0.1 once its image is published, so a pipeline gets fixes without an edit. Each release pins its own CLI version inside the workflow, the template and the image.

## The CI files

GitHub Actions, `.github/workflows/rfabric.yml`:

```yaml
on:
  pull_request:
  push:
    branches: [main]
    tags: ['**']
permissions:
  contents: read
  id-token: write
  packages: write
jobs:
  rfabric:
    uses: rfabric/cli/.github/workflows/ci.yml@v0.1
```

A called workflow can only narrow the permissions its caller grants, so the caller grants every permission one of rFabric's jobs needs; each job then keeps only its own: `plan`, `build` and `submit` the identity token, `build` the package push, `submit` a package read (it reads each pushed digest).

GitLab CI, `.gitlab-ci.yml`:

```yaml
include:
  - remote: https://raw.githubusercontent.com/rfabric/cli/v0.1/templates/rfabric.yml
```

Bitbucket Pipelines, `bitbucket-pipelines.yml`:

```yaml
definitions:
  steps:
    - step: &rfabric
        name: rFabric
        services: [docker]
        oidc:
          audiences: [rfabric]
        script:
          - pipe: docker://ghcr.io/rfabric/cli:0.1
            variables:
              RFABRIC_PROFILE: $RFABRIC_PROFILE
pipelines:
  pull-requests: {'**': [{step: *rfabric}]}
  branches: {main: [{step: *rfabric}]}
  tags:
    '**':
      - step: {<<: *rfabric, name: rFabric training, deployment: rfabric-training}
      - step: {<<: *rfabric, name: rFabric deployment, deployment: rfabric-deployment}
```

A tag runs the step twice, once in each Bitbucket deployment environment: rFabric admits training only from `rfabric-training` and a deployment only from `rfabric-deployment`, and the step whose environment the tag does not need ends without starting anything.

A repository that already has a GitLab or Bitbucket pipeline file keeps it: `rfabric init` adds the include and, to a `stages:` list without it, the stage `test` the jobs run on, or the step and its three triggers, and shows the diff before writing. On GitHub the file sits beside the existing workflows.

## The rFabric environment

The jobs act on production. A repository connected in another rFabric environment sets the CI variable `RFABRIC_PROFILE` to that environment's CLI profile (`dev`, `staging`), the same name `rfabric --profile` takes; `rfabric init` names it when the CLI's active profile is not production. The files stay byte-identical in every environment, and a pull request cannot change the variable.

| Provider | Where the variable is set | How it reaches the CLI |
|---|---|---|
| GitHub Actions | Settings > Secrets and variables > Actions > Variables, a repository (or organization) variable | rFabric's workflow sets `RFABRIC_PROFILE: ${{ vars.RFABRIC_PROFILE }}` for its jobs |
| GitLab CI | Settings > CI/CD > Variables, a project (or group) variable | GitLab gives project variables to every job |
| Bitbucket Pipelines | Repository settings > Pipelines > Repository variables | the step passes it to the pipe |

Empty or unset, the CLI uses production. A name that is not a built-in profile (`local`, `dev`, `staging`, `production`) stops the job with a usage error.

## What each job does

On GitHub and GitLab the work is split into three jobs, so that the job that runs your Dockerfiles states nothing rFabric counts as proof:

| Job (GitHub / GitLab) | rFabric identity | Runs repository code | Does |
|---|---|---|---|
| `plan` / `rfabric-plan` | yes | no | reads `rfabric.yaml` at the commit and asks rFabric what to build: the registry, the build folders whose content changed, and the GitHub environment the event needs |
| `build` / `rfabric-build` | only to request a registry sign-in | yes, the Dockerfiles | requests a registry sign-in from rFabric for the platform images its builds name in their build arguments (`RFABRIC_POLICY_IMAGE`, `RFABRIC_TRAINING_IMAGE`, `RFABRIC_ENRICHMENT_IMAGE`, `RFABRIC_SIMULATION_<ADAPTER>_IMAGE`), builds each changed folder with it for the platform of the pool that will run it and pushes the image to the registry named on the connected repository (a push sign-in from rFabric for the workspace's rFabric registry, the job's own registry login elsewhere), tagged with the build tag the plan names (a hash of the recipe, the platform and the platform images), so two builds never share a tag; GitHub builds one folder per matrix leg |
| `submit` / `rfabric-submit` | yes | no | recomputes each build recipe (the content hash of the build folder and its Dockerfile) from the commit, reads each pushed digest from the registry, and submits it with the digest the build job reported and its build tag, the event, the definitions and the assets to rFabric; then ends. A platform image published after the plan makes rFabric refuse the submission (`build_tag_superseded`): run the pipeline again |

The CLI reads the provider's identity token itself (GitHub `ACTIONS_ID_TOKEN_REQUEST_URL`, requested for the audience `rfabric`; GitLab `RFABRIC_ID_TOKEN`; Bitbucket `BITBUCKET_STEP_OIDC_TOKEN`) and exchanges it with rFabric; rFabric finds the connected repository by the token's issuer and repository id, so no client id is needed. A refused exchange stops the job with exit code 5 and the code `token_exchange_refused`; its message is rFabric's reason with its code, for example that the job's workflow is not the one rFabric trusts after an edited CI file (`workflow_not_trusted`), and the next step.

Every job checks out the commit with its Git Large File Storage content. A file that is still an LFS pointer is reported as missing content, never validated as a scene.

### Why the build job's statements are not proof

An identity token proves which job is asking, not what that job built. A pull request can edit any file in the repository, the CI file included, so a job's own statements cannot carry a required check. rFabric counts a result toward a required check, a baseline or a release only with a build proof: the commit, the build recipe and the image digest, recorded by a builder the change cannot edit.

- **GitHub.** rFabric's reusable workflow is that builder. The identity token's `job_workflow_ref` claim names the workflow file that defined the job, and rFabric admits a token only when it names `rfabric/cli/.github/workflows/ci.yml`. Inside the workflow, `build` holds the identity token only for the CLI to request the registry sign-in its build pulls the platform images with; what your Dockerfiles can read is below. `submit` runs no repository code and states only what it computes itself from the commit and reads from the registry.
- **GitLab.** The template keeps the same split. GitLab proves the builder only when the project's CI/CD configuration file setting points at rFabric's template (`templates/rfabric.yml@rfabric/cli`): the token's `ci_config_ref_uri` claim then names it. A project whose own `.gitlab-ci.yml` includes the template names its own file in that claim, so its builds are proven by rFabric's builder instead.
- **Bitbucket.** The provider cannot prove which steps a pipeline ran, so `rfabric ci` plans, builds and submits in one step and its builds are unproven. A required check then needs rFabric's builder: the customer lets the rFabric app read the repository, and rFabric builds the named folders at that commit on its own compute.
- **Other systems.** Their job signs in with a service credential, not as the connected repository, so its results are unproven whoever builds: they never satisfy the required check.

A Dockerfile reads only the build folder, the build arguments and the build secrets its `rfabric.yaml` entry names, each from the job's environment variable of that name. A pull request can edit `rfabric.yaml`, so `rfabric ci build` refuses a build secret named after a variable that carries a CI identity or an rFabric credential (`ACTIONS_ID_TOKEN_REQUEST_URL`, `ACTIONS_ID_TOKEN_REQUEST_TOKEN`, `RFABRIC_ID_TOKEN`, `BITBUCKET_STEP_OIDC_TOKEN`, `RFABRIC_CLIENT_SECRET`, `RFABRIC_ACCESS_TOKEN`, `RFABRIC_ROBOT_TOKEN`) and starts Docker without them, so no Dockerfile reaches the job's identity.

No proof, no verdict: a check without a build proof stays pending and names what is missing. It never passes on a job's statement. A build whose image in the registry differs from the one the build job reported pushing (the tag was overwritten between the two jobs) has no build proof.

## Where the result appears

The pipeline ends once the work is submitted. Connect repository installs rFabric's provider app on the repository, and the app writes the check `rFabric` on the commit and the comment on the pull request as evaluation jobs and training runs finish. The pipeline holds no token for that and needs no `pull-requests` or `checks` permission.

Use one `rfabric.yaml` per definition directory. Every CI event submission lists the definition directory paths at its commit. rFabric tracks each definition directory separately and combines results under `rfabric.yaml` for the root or `<path>/rfabric.yaml` for other paths. The check stays pending if a definition directory in the commit has not submitted, and a pull request that deletes a published definition directory fails its required evaluations. A tag has a separate check for that tag (`rFabric (<tag>)` on GitHub).

A merge publishes removal of an omitted definition directory only after every submission for that CI event is proven. GitLab and Bitbucket use the rFabric builder to verify its `rfabric.yaml` is absent. Retrying submission resumes an unfinished removal. The directory's check reads `removed` when the removal succeeds.

A pull request from a fork gets no identity token from its provider, so its pipeline cannot reach rFabric: nothing is built or submitted and the check stays pending.

## Triggers and cancellation

- **GitHub.** The CI file runs the workflow on pull requests, on pushes to the default branch and on tags. A new push to a pull request cancels superseded open executions for the same definition directory; pushes to branches and tags never cancel each other.
- **GitLab.** The jobs run in merge request pipelines and in push pipelines of the default branch and of tags, on the stage `test` (`rfabric init` adds it to a project's `stages:` list that lacks it). A newer merge request pipeline cancels them when the project has auto-cancel redundant pipelines on; default branch and tag pipelines are never cancelled. The jobs take nothing from the project's `default:` or top-level `variables:`. Needs GitLab 16.10 or newer and, for `rfabric-build`, a runner that allows privileged Docker-in-Docker services (GitLab.com's hosted runners do).
- **Bitbucket.** The step runs on pull requests, on the default branch and, twice, on tags (deployment environments `rfabric-training` and `rfabric-deployment`). It sets `services: [docker]` because it builds, and `oidc: audiences: [rfabric]`.

### Training and deployment

What a tag may start is decided by the connected repository's grants in rFabric, and Train and Deploy are off until an organization owner or admin turns them on. Each needs a protected trigger the identity token proves:

| Provider | Protection the token proves |
|---|---|
| GitHub | `submit` runs in the GitHub environment the plan names: `rfabric-training` for training, `rfabric-deployment` for a deployment. Protect those environments with required reviewers and a tag policy in the repository settings |
| GitLab | a protected tag or a protected environment |
| Bitbucket | a deployment environment with restricted deployment permissions |

For Deploy on GitHub and GitLab, tag protection covers every tag pattern of the deployments published for the grant's fleet. A protected GitLab environment can provide protection instead.

## Registries

Your images stay in your registry; rFabric stores none. The registry is named once on the connected repository.

The platform images your Dockerfiles build `FROM` (`rfabric-policy`, `rfabric-training`, `rfabric-enrichment`, `rfabric-simulation-<adapter>`) live in rFabric's distribution registry. The build job pulls them with a short-lived registry sign-in that `rfabric ci build` requests from rFabric for exactly the images the build names, signed in as the `plan` job is, so the CI files hold no credential for it. The sign-in lives in a Docker config of the build's own, deleted after the build; your own Docker sign-ins stay as they were.

| Registry | How the build job signs in to push |
|---|---|
| GitHub Container Registry | the job's own token (GitHub) |
| GitLab Container Registry | the job's own token (GitLab, `CI_REGISTRY_USER` / `CI_REGISTRY_PASSWORD`) |
| Amazon Elastic Container Registry (ECR), Google Artifact Registry (GAR) | GitLab and Bitbucket: enable the rFabric builder and give the workspace's container registry connection push access. GitHub: the reusable workflow cannot push to these registries and the API rejects `rfabricBuilder: true`. |
| Any other registry | The constant CI files do not configure a custom registry secret |

On GitHub, use GitHub Container Registry for builds that must count toward the `rFabric` check. To push to ECR or GAR, use a separate job with its own registry credentials. Its push does not provide build proof for the check.

## Other CI systems

Install the CLI (`curl -fsSL https://get.rfabric.io/cli.sh | sh`) and run `rfabric ci`: plan, build and submit in one job. The job signs in with a service credential an administrator creates for it (`rfabric credential create`): `RFABRIC_CLIENT_ID` with `RFABRIC_CLIENT_SECRET`, or with `RFABRIC_ID_TOKEN` where the credential trusts the system's identity token. It names the connected repository (`--integration-connection`, else the one the repository's URL names) and states its event: a pull request (the number and head commit Jenkins, CircleCI, Buildkite and Azure Pipelines give, else `--pull-request` and `--head-commit`) or a push to the default branch (else `--ref refs/heads/<branch>`). A tag starts nothing. Its results are unproven: they never satisfy the required check, set a baseline or count as release evidence, and a push to the default branch publishes nothing.

## Custom sequences

A pipeline that needs steps rFabric does not offer writes them as ordinary CI jobs that call the CLI. Every command returns typed fields with `--output json`, for example the run, its status and its best checkpoint from `rfabric run training <name> --output json`, so no text is parsed.

- **Identity.** Such a job is not rFabric's workflow, so it holds none of the connected repository's grants. It signs in with a service credential an administrator creates for it, with its own permissions, trust conditions and budget (`rfabric credential create`), and passes its client id as `RFABRIC_CLIENT_ID`. A job that runs `docker build` itself on a Dockerfile built `FROM` a platform image runs `rfabric auth configure-docker` first: Docker then pulls the platform image with a registry sign-in for the job's credential.
- **Results.** They appear in rFabric and on the pull request marked unproven. They never satisfy the required check, set a baseline or count as release evidence.
- **No second language.** `rfabric.yaml` gets no shell steps, expressions or loops for these cases.

## Development

| File | Role |
|---|---|
| `.github/workflows/ci.yml` | rFabric's reusable workflow (GitHub): `plan`, `build`, `submit` |
| `templates/rfabric.yml` | The GitLab template: `rfabric-plan`, `rfabric-build`, `rfabric-submit` |
| `pipe.yml`, `scripts/pipe.sh` | The Bitbucket pipe: metadata, and the image's entry point (LFS content, then `rfabric ci`) |
| `Dockerfile` | `ghcr.io/rfabric/cli:<version>`: the pinned CLI, git, Git LFS, jq, the Docker CLI with buildx; the pipe's image and the GitLab jobs' image |
| `VERSION`, `scripts/set-version.sh` | The CLI version of a release; the script stamps it into `ci.yml` (`RFABRIC_CLI_VERSION`), `templates/rfabric.yml` (job image) and `pipe.yml` (pipe image). `cli-src`'s release workflow runs it before each stable release tag |
| `.github/workflows/image.yml`, `scripts/promote.sh` | Publish the image for each stable release, then move the floating references |
| `tests/unit.sh` | `mise run test`: the promotion, the version stamping, and the trust boundary of the CI files (an identity in every job that runs `rfabric ci`, a GitHub environment for `submit` only, no input, client id or secret) |

`.github/workflows/image.yml` publishes the public GitHub Container Registry package `ghcr.io/rfabric/cli:<version>` for each stable release with the job token, then `scripts/promote.sh <version>` moves the git tag `v<major>.<minor>`, then the image tag `<major>.<minor>`, to the newest stable patch of the line whose image exists: that release or a newer one; a reference already there stays. If that release's own image cannot be read, the promotion fails and moves nothing. GitHub may cancel a pending promotion of the line when another one queues; the next promotion completes it. The git tag is pushed with the repository secret `RELEASE_GITHUB_TOKEN`, a token with Contents and Workflows write on `rfabric/cli`: the job token cannot hold the workflows permission, and GitHub may refuse it a tag move to a commit that changes `.github/workflows/`.
