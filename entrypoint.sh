#!/bin/bash
set -e

# Set default PUID and PGID if not provided (e.g., 1000:1000)
PUID=${PUID:-1000}
PGID=${PGID:-1000}

APP_DIR=${APPDIR:-"/app"}
STEAMCACHE_DIR=${STEAMCACHE_DIR:-"${APP_DIR}/steam"}
SERVER_DIR=${SERVER_DIR:-"${APP_DIR}/server"}
SERVER_BINARY_DIR=${SERVER_BINARY_DIR:-"${SERVER_DIR}/ShooterGame/Binaries/Win64"}
SERVER_BINARY=${SERVER_BINARY:-"${SERVER_BINARY_DIR}/ArkAscendedServer.exe"}

# The following block of vars should be changed by the server host
# via docker env vars(or similar), and will propegate down to this script once set there.
SERVER_MAP=${SERVER_MAP:-"TheIsland_WP"}
SERVER_MAX_PLAYERS=${SERVER_MAX_PLAYERS:-"10"}
SERVER_PASSWORD=${SERVER_PASSWORD:-""}
SERVER_NAME=${SERVER_NAME:-"Developmental ASA API Docker Server"}
SERVER_OPTIONS_EXTRAS=${SERVER_OPTIONS_EXTRAS:-""}
SERVER_RCON_PORT=${SERVER_RCON_PORT:-"27010"}
SERVER_ADMIN_PASSWORD=${SERVER_ADMIN_PASSWORD:-"PleaseChangeMe10134"}
SERVER_MODS=${SERVER_MODS:-""}
SERVER_PUBLIC_IP_OVERRIDE=${SERVER_PUBLIC_IP_OVERRIDE:-""}


LAUNCH_STRING=""
ARGBUILD_SERVER_OPTIONS_EXTRAS=""
# If "SERVER_ENABLE_BATTLEYE" variable is set to *anything*, leave BattlEye enabled
if [ "$SERVER_ENABLE_BATTLEYE" = "true" ]; then
    ARGBUILD_SERVER_OPTIONS_EXTRAS=""
else
    ARGBUILD_SERVER_OPTIONS_EXTRAS="-NoBattlEye"
fi
if [ -n "$SERVER_OPTIONS_EXTRAS" ]; then
    ARGBUILD_SERVER_OPTIONS_EXTRAS="$SERVER_OPTIONS_EXTRAS $ARGBUILD_SERVER_OPTIONS_EXTRAS"
fi
if [ -n "$SERVER_PUBLIC_IP_OVERRIDE" ]; then
    ARGBUILD_SERVER_OPTIONS_EXTRAS="-MULTIHOME -ServerIP=$SERVER_PUBLIC_IP_OVERRIDE -ip=$SERVER_PUBLIC_IP_OVERRIDE $ARGBUILD_SERVER_OPTIONS_EXTRAS"
    
fi

if [ -n "$ARGBUILD_SERVER_OPTIONS_EXTRAS" ]; then
    ARGBUILD_SERVER_OPTIONS_EXTRAS=" $ARGBUILD_SERVER_OPTIONS_EXTRAS"
fi

ARGBUILD_SERVER_OPTIONS_EXTRAS="$ARGBUILD_SERVER_OPTIONS_EXTRAS -WinLiveMaxPlayers=$SERVER_MAX_PLAYERS"

LAUNCH_STRING="$SERVER_MAP?RCONEnabled=true?RCONPort=$SERVER_RCON_PORT?ServerPassword=$SERVER_PASSWORD?SessionName=\"$SERVER_NAME\"?ServerAdminPassword=\"$SERVER_ADMIN_PASSWORD\""

# groupmod -o -g "$PGID" warden 2>/dev/null >/dev/null
# usermod -o -u "$PUID" -g "$PGID" warden 2>/dev/null >/dev/null

# Get the current owner UID of the directory
CURRENT_UID=$(stat -c '%u' "/app")
GOSU_LAUNCH="gosu warden "

# Check if PUID is set and doesn't match the current folder ownership
if [ -n "$PUID" ] && [ "$CURRENT_UID" -ne "$PUID" ]; then
    echo "Owner of /app folder is different ID than \$PUID ($CURRENT_UID vs $PUID). Fixing ownership via CHOWN..."
    chown -R "$PUID" "/app"
fi

if [ "$(id -u)" -eq "${PUID}" ]; then
    echo "Rootless envrionment detected."
    GOSU_LAUNCH=""
fi

server_pid=""

cleanup() {
    echo "Caught TERMINATE signal. Stopping server..."
    { rcon -a localhost:$SERVER_RCON_PORT -p $SERVER_ADMIN_PASSWORD -T 6s doexit \
    && echo "Safe server shutdown request sent via RCON!"; } \
    || echo "Server failed to safely stop via RCON! Save file corruption is now very possible - fix this immediately!" && touch ${APP_DIR}/SERVER_STOPPED_UNSAFELY_WARNING_MARKER
    # kill -TERM "$server_pid"
    # exit 0
}
trap 'cleanup' TERM
cd ${APP_DIR}

# echo "Fetching latest SteamCMD caches..."
# HOME=${STEAMCACHE_DIR} ${GOSU_LAUNCH}steamcmd +@sSteamCmdForcePlatformType windows +quit 2>/dev/null >/dev/null

echo "Updating game server files with SteamCMD..."
HOME=$STEAMCACHE_DIR ${GOSU_LAUNCH}steamcmd +@sSteamCmdForcePlatformType windows \
    +force_install_dir ${SERVER_DIR} \
    +login anonymous \
    +app_update 2430930 validate \
    +quit
echo "SteamCMD Finished."

cd $SERVER_BINARY_DIR/../
echo "Launching Game Server Binary..."
echo "Server Map: ${SERVER_MAP}"
echo "Launch Opts=${LAUNCH_STRING}"
echo "Arg Builder=${ARGBUILD_SERVER_OPTIONS_EXTRAS}"
${GOSU_LAUNCH}xvfb-run -a wine $SERVER_BINARY $LAUNCH_STRING -oldconsole -mods=$SERVER_MODS $ARGBUILD_SERVER_OPTIONS_EXTRAS & server_pid=$!

wait "$server_pid"
echo "Server process terminated."