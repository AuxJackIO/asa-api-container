#!/bin/bash
set -e

# Set default PUID and PGID if not provided (e.g., 1000:1000)
PUID=${PUID:-1000}
PGID=${PGID:-1000}

# Folder location env vars, with default fallbacks if they arnt already set.
APP_DIR=${APPDIR:-"/app"}
STEAMCACHE_DIR=${STEAMCACHE_DIR:-"${APP_DIR}/steam"}
SERVER_DIR=${SERVER_DIR:-"${APP_DIR}/server"}
SERVER_BINARY_DIR=${SERVER_BINARY_DIR:-"${SERVER_DIR}/ShooterGame/Binaries/Win64"}
SERVER_BINARY=${SERVER_BINARY:-"${SERVER_BINARY_DIR}/ArkAscendedServer.exe"}

SERVER_LOGS_DIR=${SERVER_LOGS_DIR:-"${SERVER_DIR}/ShooterGame/Saved/Logs"}
RCON_LOGS=${RCON_LOGS:-"${SERVER_LOGS_DIR}/ContainerRconCommands.log"}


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

GOSU_LAUNCH="gosu warden "
if [ "$(id -u)" -eq "${PUID}" ]; then
    printf "Rootless envrionment detected.\n"
    GOSU_LAUNCH=""
fi

if [ -n "$GOSU_LAUNCH" ]; then
    groupmod -o -g "$PGID" warden || printf "Failed to modify group GID to PGID.\n"
    usermod -o -u "$PUID" -g "$PGID" warden || printf "Failed to modify user UID to PUID.\n"

    # Get the current owner UID of the directory
    current_uid=$(stat -c '%u' "/app")

    # Check if PUID is set and doesn't match the current folder ownership
    if [ -n "$PUID" ] && [ "$current_uid" -ne "$PUID" ]; then
        echo "Owner of /app folder is different ID than \$PUID ($current_uid vs $PUID). Fixing ownership via CHOWN..."
        chown -R "$PUID" "/app"
    fi

fi

server_pid=""

trystop() {
    if rcon -a localhost:$SERVER_RCON_PORT -p $SERVER_ADMIN_PASSWORD -T 5s saveworld | grep -q "World Saved"; then
        printf "%(%Y-%m-%d %H:%M:%S)T Server world save confirmed via RCON.\n" -1 | tee -a ${RCON_LOGS}
        sleep 2
        rcon -a localhost:$SERVER_RCON_PORT -p $SERVER_ADMIN_PASSWORD -T 3s doexit
        sleep 1
        return 0
    fi
    return 1
}

cleanup() {
    printf "Caught TERMINATE signal. Stopping server...\n"
    if ! trystop; then
        printf "%(%Y-%m-%d %H:%M:%S)T Server failed to safely stop via RCON! Save file corruption is now very possible - fix this immediately!" -1 | tee -a ${RCON_LOGS}
    fi
}
trap 'cleanup' TERM


cd $APP_DIR

printf "Updating game server files with SteamCMD..."
HOME=$STEAMCACHE_DIR ${GOSU_LAUNCH}steamcmd +@sSteamCmdForcePlatformType windows \
    +force_install_dir $SERVER_DIR \
    +login anonymous \
    +app_update 2430930 validate \
    +quit
printf "SteamCMD Updates Finished..."

cd $SERVER_BINARY_DIR

printf "
Launching Game Server Binary...
Current Time: %(%Y-%m-%d %H:%M:%S)T
Server Map: %s
Launch Opts: %s
Arg Builder: %s
" -1 "$SERVER_MAP" "$LAUNCH_STRING" "$ARGBUILD_SERVER_OPTIONS_EXTRAS"

${GOSU_LAUNCH}xvfb-run -a wine $SERVER_BINARY $LAUNCH_STRING -oldconsole -mods=$SERVER_MODS $ARGBUILD_SERVER_OPTIONS_EXTRAS 2> >(awk '{ print strftime("[%Y-%m-%d %H:%M:%S]"), $0; fflush(); }' >> "$SERVER_LOGS_DIR/LatestServerLaunchErrors.log") & server_pid=$!
printf "%(%Y-%m-%d %H:%M:%S)T Server started with PID '%s'.\n" -1 "$server_pid"

wait "$server_pid"
printf "%(%Y-%m-%d %H:%M:%S)T Server process exited." -1