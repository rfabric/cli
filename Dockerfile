# ghcr.io/rfabric/cli:<version>: the pinned rfabric CLI with what `rfabric ci` needs in a CI
# job (git, Git Large File Storage, jq, the Docker CLI with buildx); the Bitbucket pipe
# (ENTRYPOINT scripts/pipe.sh) and the job image of the GitLab template templates/rfabric.yml
# (entrypoint: [""]).
#
#   docker buildx build --platform linux/amd64,linux/arm64 --build-arg RFABRIC_VERSION=<version> .
#
# RFABRIC_VERSION defaults to VERSION.
FROM docker:29.10.1-cli@sha256:4e60c31615e83523afbb59773b25d055c0da9edcd5f80a4c6a6eebad49de1a25 AS docker-cli

FROM debian:bookworm-slim@sha256:734a72b3d6142a71993b4bc580ca01d8ca687f77a2c422d96a961d3376b179bc
# safe.directory: the clone directory belongs to another user than the job; git reads HEAD there.
RUN apt-get update \
    && apt-get install -y --no-install-recommends bash ca-certificates curl git git-lfs jq \
    && rm -rf /var/lib/apt/lists/* \
    && git config --system --add safe.directory '*' \
    && git lfs install --system --skip-repo
COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker-cli /usr/local/libexec/docker/cli-plugins/docker-buildx /usr/local/libexec/docker/cli-plugins/docker-buildx

ARG RFABRIC_VERSION
COPY VERSION /tmp/VERSION
# The installer is downloaded first, so a failed download fails the build, and the build checks
# that the installed CLI is the pinned version.
RUN version="${RFABRIC_VERSION:-$(cat /tmp/VERSION)}" \
    && version="${version#v}" \
    && curl -fsSL -o /tmp/cli.sh https://get.rfabric.io/cli.sh \
    && RFABRIC_VERSION="v$version" RFABRIC_INSTALL_DIR=/usr/local/bin sh /tmp/cli.sh \
    && rfabric version --output json | jq -e --arg version "$version" '.version == $version' > /dev/null \
    && rm /tmp/VERSION /tmp/cli.sh

COPY scripts/pipe.sh /opt/rfabric/scripts/pipe.sh
ENTRYPOINT ["/opt/rfabric/scripts/pipe.sh"]
