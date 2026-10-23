#!/bin/sh
set -e

# Set default PUID and PGID if not provided (e.g., 1000:1000)
PUID=${PUID:-1000}
PGID=${PGID:-1000}

APP_DIR=${APPDIR:-"/app"}
SERVER_DIR=${SERVER_DIR:-"${APP_DIR}/server"}
SERVER_BINARY_DIR=${SERVER_BINARY_DIR:-"${SERVER_DIR}/ShooterGame/Binaries/Win64"}
SERVER_BINARY=${SERVER_BINARY:-"${SERVER_BINARY_DIR}/ArkAscendedServer.exe"}

SERVER_MAP=${SERVER_MAP:-"TheIsland_WP"}
SERVER_MAX_PLAYERS=${SERVER_MAX_PLAYERS:-"10"}
SERVER_PASSWORD=${SERVER_PASSWORD:-""}
SERVER_NAME=${SERVER_NAME:-"Developmental ASA API Docker Server"}
SERVER_OPTIONS_EXTRAS=${SERVER_OPTIONS_EXTRAS:-""}
SERVER_RCON_PORT=${SERVER_RCON_PORT:-"27010"}
SERVER_ADMIN_PASSWORD=${SERVER_ADMIN_PASSWORD:-"PleaseChangeMe10134"}

LAUNCH_STRING=""
ARGBUILD_BATTLEYE=" -NoBattlEye"
ARGBUILD_SERVER_OPTIONS_EXTRAS=""
# If "SERVER_ENABLE_BATTLEYE" variable is set to *anything*, dont disable battleye
if [ -n "${SERVER_ENABLE_BATTLEYE}" ]; then
    ARGBUILD_BATTLEYE=""
fi
if [ -n "${SERVER_OPTIONS_EXTRAS}" ]; then
    ARGBUILD_SERVER_OPTIONS_EXTRAS=" ${SERVER_OPTIONS_EXTRAS}"
fi

LAUNCH_STRING="${SERVER_MAP}?RCONEnabled=true?RCONPort=${SERVER_RCON_PORT}?ServerAdminPassword=${SERVER_ADMIN_PASSWORD}${ARGBUILD_BATTLEYE} -WinLiveMaxPlayers=${SERVER_MAX_PLAYERS}${SERVER_OPTIONS_EXTRAS}"

groupmod -o -g "$PGID" warden 2>/dev/null >/dev/null
usermod -o -u "$PUID" -g "$PGID" warden 2>/dev/null >/dev/null

# Get the current owner UID of the directory
CURRENT_UID=$(stat -c '%u' "/app")

# Check if PUID is set and doesn't match the current folder ownership
if [ -n "$PUID" ] && [ "$CURRENT_UID" -ne "$PUID" ]; then
    echo "Owner of /app folder is different ID than \$PUID ($CURRENT_UID vs $PUID). Fixing ownership via CHOWN..."
    chown -R "$PUID" "/app"
fi

server_pid=""

cleanup() {
    echo "Caught TERMINATE signal. Stopping server..."
    rcon -a 127.0.0.1:${SERVER_RCON_PORT} -p ${SERVER_ADMIN_PASSWORD} -T 1 saveworld \
    && sleep 2 \
    && rcon -a 127.0.0.1:${SERVER_RCON_PORT} -p ${SERVER_ADMIN_PASSWORD} -T 1 doexit \
    && sleep 4 \
    && echo "Server was safely stopped via RCON." \
    || echo "Server failed to safely stop via RCON! Save file corruption is now very possible - fix this immediately!" \
    && touch ${APP_DIR}/SERVER_STOPPED_UNSAFELY_WARNING_MARKER
    kill -TERM "$server_pid"
    exit 0
}
trap 'cleanup' TERM

echo "Updating game server files with SteamCMD..."
cd ${SERVER_DIR}
gosu warden steamcmd +@sSteamCmdForcePlatformType windows \
    +force_install_dir ${SERVER_DIR} \
    +login anonymous \
    +app_update 2430930 validate \
    +quit


cd ${SERVER_BINARY_DIR}
echo "Launching Game Server Binary..."
gosu warden xvfb-run wine ${SERVER_BINARY} ${LAUNCH_STRING} & server_pid=$!

wait "$server_pid"
echo "Server process terminated."


