# syntax=docker/dockerfile:1
#
# insync-docker — containerized Insync (insync-headless) Google Drive client.
#
# Base: Debian bookworm (slim). Insync ships a single .deb that covers
# buster -> bookworm/trixie. To move to trixie, change INSYNC_CODENAME below
# and the FROM tag together.
#
# Pinned by digest for reproducible builds; the tag is kept for readability.
# Dependabot (.github/dependabot.yml) proposes digest/tag bumps weekly.
FROM debian:bookworm-slim@sha256:60eac759739651111db372c07be67863818726f754804b8707c90979bda511df

ARG INSYNC_CODENAME=bookworm

# Bash with pipefail so a failing curl in the keyring pipe aborts the build
# instead of silently installing with an empty/partial keyring.
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

LABEL org.opencontainers.image.title="insync-docker" \
      org.opencontainers.image.description="Containerized Insync (insync-headless) Google Drive sync client, NAS/ZimaOS friendly" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.source="https://github.com/atmosmaciel/insync-docker"

# C.UTF-8 keeps the ncurses management TUIs (manage_selective_sync / manage_ignore_list) sane.
ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PUID=1000 \
    PGID=1000 \
    TZ=Etc/UTC \
    INSYNC_DATA=/data \
    INSYNC_USER=insync \
    DOWNLOAD=link \
    PROXY_MODE=NONE \
    CUSTOM_SCRIPTS_DIR=/custom-scripts

# hadolint ignore=DL3008
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        gnupg \
        gosu \
        tini \
        tzdata; \
    # Current Insync APT repo: signed-by keyring (apt-key is deprecated).
    curl -fsSL https://apt.insync.io/insynchq.gpg \
        | gpg --dearmor -o /usr/share/keyrings/insynchq.gpg; \
    echo "deb [signed-by=/usr/share/keyrings/insynchq.gpg] http://apt.insync.io/debian ${INSYNC_CODENAME} non-free contrib" \
        > /etc/apt/sources.list.d/insync.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends insync-headless; \
    # Create the unprivileged runtime user (uid/gid adjustable at runtime via PUID/PGID).
    groupadd --gid 1000 "${INSYNC_USER}"; \
    useradd --uid 1000 --gid 1000 --home-dir "${INSYNC_DATA}" --shell /bin/bash "${INSYNC_USER}"; \
    # Cleanup.
    apt-get clean; \
    rm -rf /var/lib/apt/lists/* /root/.config/Insync

COPY rootfs/ /

RUN set -eux; \
    chmod +x \
        /usr/local/bin/entrypoint.sh \
        /usr/local/bin/insync-authorize \
        /usr/local/bin/manage-sync \
        /usr/local/bin/manage-ignore \
        /usr/local/bin/healthcheck.sh

VOLUME ["/data"]

# Insync exposes no network service; health is the sync daemon status.
HEALTHCHECK --interval=1m --timeout=10s --start-period=2m --retries=3 \
    CMD ["/usr/local/bin/healthcheck.sh"]

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["insync-headless", "start", "--no-daemon"]
