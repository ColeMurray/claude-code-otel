FROM node:22-slim

ARG STATS_VERSION=0.1.5

# better-sqlite3 ships prebuilt binaries for linux glibc on amd64 and arm64.
# The toolchain is a fallback for platforms where the download fails.
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 make g++ \
 && npm install -g @telemetry-dev/stats@${STATS_VERSION} \
 && apt-get purge -y python3 make g++ \
 && apt-get autoremove -y \
 && rm -rf /var/lib/apt/lists/* /root/.npm

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 3847
ENTRYPOINT ["/entrypoint.sh"]
