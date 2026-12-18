FROM ghcr.io/steamcmd/steamcmd:debian-13

ARG PUID=1000
ARG PGID=1000
ARG RCONCLI_VERSION=0.10.3

ENV PUID=${PUID}
ENV PGID=${PGID}
ENV RCONCLI_VERSION=${RCONCLI_VERSION}
ENV HOME=/app

RUN dpkg --add-architecture i386 \
 && apt-get update -y \
 && apt-get install -y --no-install-recommends wine wine32 wine64 gosu xvfb xauth wget gosu sudo \
 && rm -rf /var/lib/apt/lists/*

# 1. Create a system group and user
RUN groupadd --system -g ${PGID} warden \
    && useradd --system -u ${PUID} --gid warden --create-home --shell /bin/false warden

RUN mkdir -p /app/{server,wineprefix,steam} /mono /rcon
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh

# Install RCON-CLI so we can use it to stop server later on
RUN wget -P /rcon "https://github.com/gorcon/rcon-cli/releases/download/v${RCONCLI_VERSION}/rcon-${RCONCLI_VERSION}-amd64_linux.tar.gz"
RUN tar -xzf "/rcon/rcon-${RCONCLI_VERSION}-amd64_linux.tar.gz" -C /rcon/ "rcon-${RCONCLI_VERSION}-amd64_linux" --strip-components=1
RUN rm -f /rcon/rcon-${RCONCLI_VERSION}-amd64_linux.tar.gz
RUN ls -lah /rcon/
RUN chmod 755 /rcon/rcon
RUN ln -s /rcon/rcon /usr/bin/rcon

ENV WINEPREFIX=/app/wineprefix
ENV WINEARCH=win64

RUN chown -R warden:warden /app /mono /rcon

USER warden
WORKDIR /app

# Configure Wine
RUN wineboot --init

# Install Mono Runtime for .NET Applications
RUN wget -O /mono/wine-mono-x86.msi https://github.com/wine-mono/wine-mono/releases/download/wine-mono-11.2.1/wine-mono-11.2.1-x86.msi
RUN wine msiexec /i /mono/wine-mono-x86.msi

USER root

# Run the application
ENTRYPOINT ["/app/entrypoint.sh"]
