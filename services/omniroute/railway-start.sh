#!/bin/bash
# Railway entrypoint for OmniRoute. Runs as root only to prepare the volume,
# then starts OmniRoute as the image's `node` user (UID 1000).
#
# Rule: no variable value may stop the deploy. Invalid values are logged and
# replaced by the default. An unusable dashboard password locks the login with
# a random password nobody knows (fail closed) and says how to fix it.
set -uo pipefail

APP_UID=1000
APP_GID=1000
DEFAULT_PORT=20128
LIVE_WS_INTERNAL_PORT=20132
MIN_PASSWORD_LENGTH=8
RECOMMENDED_PASSWORD_LENGTH=16
MAX_PASSWORD_LENGTH=200
MIN_API_KEY_LENGTH=24
MAX_API_KEY_LENGTH=256

log() { printf '[railway] %s\n' "$*"; }

is_port() { [[ "$1" =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }

random_hex() { od -An -N32 -tx1 /dev/urandom | tr -d ' \n'; }

is_true() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
    1|true|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

# --- Network ----------------------------------------------------------------
setup_network() {
  PORT="${PORT:-$DEFAULT_PORT}"
  if ! is_port "$PORT" || (( 10#$PORT == LIVE_WS_INTERNAL_PORT )); then
    log "WARNING: PORT must be a free port number between 1 and 65535 (got '${PORT}'). Using ${DEFAULT_PORT}."
    PORT="$DEFAULT_PORT"
  fi
  PORT="$((10#$PORT))"
  # One Railway domain routes to one port: dashboard and /v1 must share PORT.
  for name in API_PORT DASHBOARD_PORT; do
    if [[ -n "${!name:-}" && "${!name}" != "$PORT" ]]; then
      log "${name}=${!name} is ignored: dashboard and API share PORT=${PORT}, the port Railway routes to."
    fi
    unset "$name"
  done

  local host="${OMNIROUTE_HOSTNAME:-::}"
  if [[ "$host" != "::" && "$host" != "0.0.0.0" ]]; then
    log "WARNING: OMNIROUTE_HOSTNAME must be :: or 0.0.0.0 (got '${host}'); Railway cannot reach other addresses. Using ::."
    host="::"
  fi
  if [[ "$host" == "::" && ! -s /proc/net/if_inet6 ]]; then
    log "No IPv6 in this container: listening on 0.0.0.0."
    host="0.0.0.0"
  fi
  export PORT OMNIROUTE_HOSTNAME="$host"
}

# --- Data volume --------------------------------------------------------------
setup_data_dir() {
  local wanted="${RAILWAY_VOLUME_MOUNT_PATH:-/app/data}"
  if [[ -n "${DATA_DIR:-}" && "$DATA_DIR" != "$wanted" ]]; then
    log "DATA_DIR=${DATA_DIR} is ignored: OmniRoute keeps its data on the volume at ${wanted}."
  fi
  DATA_DIR="$wanted"
  export DATA_DIR
  if [[ -z "${RAILWAY_VOLUME_MOUNT_PATH:-}" ]]; then
    log "WARNING: no volume attached. Providers, keys and settings are lost on every redeploy; attach a volume at /app/data."
  fi
  mkdir -p "$DATA_DIR" 2>/dev/null || true
  if (( EUID == 0 )); then
    # Railway mounts volumes owned by root; OmniRoute runs as UID 1000.
    if [[ -n "$(find "$DATA_DIR" -xdev \( ! -uid "$APP_UID" -o ! -gid "$APP_GID" \) -print -quit 2>/dev/null)" ]]; then
      chown -R "$APP_UID:$APP_GID" "$DATA_DIR" || log "WARNING: could not change the owner of ${DATA_DIR}."
    fi
    chmod 0700 "$DATA_DIR" 2>/dev/null || true
  fi
}

# --- Memory ------------------------------------------------------------------
container_limit_mb() {
  local raw=""
  if [[ -r /sys/fs/cgroup/memory.max ]]; then
    raw="$(cat /sys/fs/cgroup/memory.max)"
  elif [[ -r /sys/fs/cgroup/memory/memory.limit_in_bytes ]]; then
    raw="$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes)"
  fi
  if [[ "$raw" =~ ^[0-9]+$ ]] && (( raw > 0 && raw < 1099511627776 )); then
    echo $(( raw / 1048576 ))
  fi
}

setup_memory() {
  local limit heap requested="${OMNIROUTE_MEMORY_MB:-}"
  limit="$(container_limit_mb)"
  if [[ -n "$requested" ]]; then
    if [[ "$requested" =~ ^[0-9]{1,6}$ ]] && (( 10#$requested >= 128 && 10#$requested <= 65536 )); then
      heap=$((10#$requested))
      if [[ -n "$limit" ]] && (( heap * 100 > limit * 85 )); then
        log "WARNING: OMNIROUTE_MEMORY_MB=${heap} is close to or above this service's ${limit} MB memory limit; Node may be killed for running out of memory."
      fi
    else
      log "WARNING: OMNIROUTE_MEMORY_MB must be a number of MB between 128 and 65536 (got '${requested}'). Sizing the heap automatically."
      requested=""
    fi
  fi
  if [[ -z "$requested" ]]; then
    if [[ -n "$limit" ]]; then
      # Half of the container for the V8 heap; the rest is native memory,
      # SQLite and the small launcher process.
      heap=$(( limit / 2 ))
      (( heap > 1024 )) && heap=1024
      (( heap < 160 )) && heap=160
    else
      heap=1024
    fi
  fi
  export OMNIROUTE_MEMORY_MB="$heap"
  log "memory: limit ${limit:-unknown} MB, Node heap ${heap} MB"
  if [[ -n "$limit" ]] && (( limit < 450 )); then
    log "WARNING: ${limit} MB is less than OmniRoute needs to start reliably; give the service at least 512 MB."
  fi
}

# --- Dashboard password ----------------------------------------------------------
setup_password() {
  local password="${OMNIROUTE_PASSWORD:-}" name="OMNIROUTE_PASSWORD" problem=""
  if [[ -z "$password" && -n "${INITIAL_PASSWORD:-}" ]]; then
    password="$INITIAL_PASSWORD" name="INITIAL_PASSWORD"
  fi
  if (( ${#password} < MIN_PASSWORD_LENGTH )); then
    problem="is empty or shorter than ${MIN_PASSWORD_LENGTH} characters"
  elif (( ${#password} > MAX_PASSWORD_LENGTH )); then
    problem="is longer than ${MAX_PASSWORD_LENGTH} characters"
  elif [[ "$password" == *$'\n'* || "$password" == *$'\r'* ]]; then
    problem="must be a single line"
  elif [[ "$password" =~ ^[[:space:]] || "$password" =~ [[:space:]]$ ]]; then
    problem="must not start or end with a space"
  elif [[ "$(printf '%s' "$password" | tr '[:lower:]' '[:upper:]')" == "CHANGEME" ]]; then
    problem="is a publicly known placeholder"
  fi

  if [[ -n "$problem" ]]; then
    log "WARNING: ${name} ${problem}. The dashboard login is locked (a random password nobody knows is used if none is stored yet)."
    log "Fix: set OMNIROUTE_PASSWORD to ${MIN_PASSWORD_LENGTH}-${MAX_PASSWORD_LENGTH} characters in the service Variables and redeploy; it then becomes the dashboard password."
    INITIAL_PASSWORD="$(random_hex)"
    RAILWAY_PASSWORD_STATE=locked
  else
    INITIAL_PASSWORD="$password"
    RAILWAY_PASSWORD_STATE=set
    if (( ${#password} < RECOMMENDED_PASSWORD_LENGTH )); then
      log "WARNING: ${name} has fewer than ${RECOMMENDED_PASSWORD_LENGTH} characters. The dashboard is public and holds your provider keys; use a longer password."
    fi
  fi
  export INITIAL_PASSWORD RAILWAY_PASSWORD_STATE
  unset OMNIROUTE_PASSWORD
}

# --- Gateway API key -------------------------------------------------------------
check_api_key() {
  local name="$1" key="${!1:-}"
  [[ -z "$key" ]] && return 0
  if (( ${#key} < MIN_API_KEY_LENGTH || ${#key} > MAX_API_KEY_LENGTH )) || [[ ! "$key" =~ ^[A-Za-z0-9._~+/=-]+$ ]]; then
    log "WARNING: ${name} must be ${MIN_API_KEY_LENGTH}-${MAX_API_KEY_LENGTH} characters of A-Z a-z 0-9 . _ ~ + / = - and is ignored. /v1 accepts only API keys created in the dashboard until you fix it and redeploy."
    unset "$name"
    return 1
  fi
}

setup_api_key() {
  check_api_key OMNIROUTE_API_KEY || true
  check_api_key ROUTER_API_KEY || true
  if [[ -z "${OMNIROUTE_API_KEY:-}" && -z "${ROUTER_API_KEY:-}" ]]; then
    log "OMNIROUTE_API_KEY is not set: /v1 accepts only API keys created in the dashboard."
  fi
  if [[ -n "${REQUIRE_API_KEY:-}" ]] && ! is_true "$REQUIRE_API_KEY"; then
    log "REQUIRE_API_KEY=${REQUIRE_API_KEY} is ignored: the API is on a public domain and always requires a key."
  fi
  export REQUIRE_API_KEY=true
}

# --- Start -----------------------------------------------------------------------
as_app() {
  if (( EUID == 0 )); then
    setpriv --reuid="$APP_UID" --regid="$APP_GID" --init-groups --no-new-privs \
      env HOME=/home/node USER=node LOGNAME=node "$@"
  else
    "$@"
  fi
}

main() {
  log "OmniRoute ${OMNIROUTE_TEMPLATE_VERSION:-} for Railway"
  setup_network
  setup_data_dir
  setup_memory
  setup_password
  setup_api_key

  cd /app || exit 1
  as_app node /app/railway/railway-setup.mjs pre || log "WARNING: pre-start step failed; OmniRoute starts anyway."
  as_app node /app/railway/railway-setup.mjs post &

  log "starting OmniRoute on ${OMNIROUTE_HOSTNAME} port ${PORT}"
  if (( EUID == 0 )); then
    exec setpriv --reuid="$APP_UID" --regid="$APP_GID" --init-groups --no-new-privs \
      env HOME=/home/node USER=node LOGNAME=node /app/check-permissions.sh node dev/run-standalone.mjs
  fi
  exec /app/check-permissions.sh node dev/run-standalone.mjs
}

if [[ "${RAILWAY_START_LIBRARY_ONLY:-}" != "1" ]]; then
  main "$@"
fi
