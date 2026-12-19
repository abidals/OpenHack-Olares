# syntax=docker/dockerfile:1
# OpenHack standalone app image.
#
# The build context must contain the release binaries as:
#   openhack-linux-amd64
#   openhack-linux-arm64
# docker/build.sh downloads the official GitHub release archives, verifies
# their SHA-256 checksums and extracts the binaries for both architectures.
#
# The app is a single self-contained executable (Bun runtime + dashboard
# assets); it needs glibc, which debian:bookworm-slim provides.

FROM debian:bookworm-slim
ARG TARGETARCH

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libstdc++6 \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 1000 openhack \
    && useradd -u 1000 -g openhack -d /home/openhack -m -s /usr/sbin/nologin openhack

COPY openhack-linux-${TARGETARCH} /usr/local/bin/openhack
RUN chmod 0755 /usr/local/bin/openhack \
    && mkdir -p /data /home/openhack/Home \
    && chown -R 1000:1000 /data /home/openhack

USER 1000:1000
ENV OPENHACK_HOME=/data \
    OPENHACK_TELEMETRY=0 \
    OPENHACK_NO_UPDATE_CHECK=1
EXPOSE 6969
ENTRYPOINT ["openhack", "dashboard", "--no-open", "--home", "/data", "--port", "6969"]