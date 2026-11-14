# syntax=docker/dockerfile:1
#
# OmniRoute (MIT) for Railway: the official image, pinned by version and
# digest, plus a small start-up wrapper. Nothing is downloaded at build time.
#
#   - railway-start.sh   validates every variable (bad values fall back to the
#                        default with a warning), prepares the volume, sizes
#                        the Node heap from the container's memory limit and
#                        starts OmniRoute as the image's `node` user.
#   - railway-setup.mjs  keeps the dashboard password in step with
#                        OMNIROUTE_PASSWORD, keeps dashboard login on and blocks
#                        keyless third-party providers by default.
#
# Base: diegosouzapw/omniroute:3.8.53 (upstream release v3.8.53, 2026-11-06),
# multi-arch index digest checked 2026-11-14 on Docker Hub. The image is built
# by the upstream project from cheaper-inference/OmniRoute's Dockerfile
# (target runner-base, Node.js 26.12.1 on Debian trixie slim).
FROM diegosouzapw/omniroute:3.8.53@sha256:b52a17661a1aff42ffb78f349f423e986dfc55b57274f28559f8387622ef8ee4

# The wrapper needs root once per start to hand the Railway volume (mounted
# as root) to UID 1000; OmniRoute itself runs unprivileged via setpriv.
USER root

# The directory is created first: COPY --chmod would create it with the
# file mode (STANDARD lesson 22).
RUN install -d -m 0755 -o root -g root /app/railway
COPY railway-config.mjs railway-setup.mjs /app/railway/
COPY railway-start.sh /usr/local/bin/railway-start.sh
RUN chmod 0644 /app/railway/railway-config.mjs /app/railway/railway-setup.mjs \
 && chmod 0755 /usr/local/bin/railway-start.sh \
 && command -v setpriv \
 && node /app/railway/railway-setup.mjs selftest \
 && bash -n /usr/local/bin/railway-start.sh

# The base image sets OMNIROUTE_MEMORY_MB=1024 and a matching NODE_OPTIONS
# heap flag; both are cleared so railway-start.sh can tell a value the user
# set from the image default and size the heap from the container limit.
ENV OMNIROUTE_TEMPLATE_VERSION=3.8.53 \
    OMNIROUTE_MEMORY_MB= \
    NODE_OPTIONS= \
    PORT=20128 \
    DATA_DIR=/app/data \
    OMNIROUTE_HOSTNAME=:: \
    REQUIRE_API_KEY=true \
    NEXT_TELEMETRY_DISABLED=1

WORKDIR /app
EXPOSE 20128

# Railway runs its own init as PID 1; the wrapper ends in `exec`, so OmniRoute's
# launcher receives SIGTERM directly and forwards it to the server.
ENTRYPOINT ["/usr/local/bin/railway-start.sh"]
CMD []
