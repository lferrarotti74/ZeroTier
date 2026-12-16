#!/bin/sh

ZT_HOME=/var/lib/zerotier-one
DEFAULT_PRIMARY_PORT=9993
DAEMON_JOB=""

log_header() {
  printf "\r=>"
  return 0
}

log_detail_header() {
  printf "\r===>"
  return 0
}

log() {
  echo "$(log_header)" "$@"
  return 0
}

log_params() {
  title=$1
  shift
  log "$title" "[$*]"
  return 0
}

log_detail_params() {
  title=$1
  shift
  echo "$(log_detail_header)" "$title" "[$*]"
  return 0
}

die() {
  log "ERROR: $*" >&2
  exit 1
}

# ---------------------------------------------------------------------------
# Validation. Everything is checked before anything is written, so that a typo
# stops the container instead of damaging the stored configuration.
# ---------------------------------------------------------------------------

# Whole-value regex match; values containing line breaks never match
matches() {
  value=$1
  pattern=$2
  [ "$(printf '%s' "$value" | wc -l)" -eq 0 ] && printf '%s' "$value" | grep -qE "^($pattern)\$"
  return $?
}

check_bool() {
  name=$1
  value=$2
  [ -z "$value" ] || matches "$value" 'true|false' || die "$name must be 'true' or 'false', got '$value'"
  return 0
}

check_number() {
  name=$1
  value=$2
  min=$3
  max=$4
  [ -z "$value" ] && return 0
  matches "$value" '0|[1-9][0-9]{0,4}' && [ "$value" -ge "$min" ] && [ "$value" -le "$max" ] ||
    die "$name must be a number from $min to $max, got '$value'"
  return 0
}

check_bool ZT_PORT_MAPPING_ENABLED "$ZT_PORT_MAPPING_ENABLED"
check_bool ZT_ALLOW_TCP_FALLBACK_RELAY "$ZT_ALLOW_TCP_FALLBACK_RELAY"
check_bool ZT_ALLOW_SECONDARY_PORT "$ZT_ALLOW_SECONDARY_PORT"
check_bool ZT_FORCE_TCP_RELAY "$ZT_FORCE_TCP_RELAY"
check_bool ZT_MULTICORE_ENABLED "$ZT_MULTICORE_ENABLED"
check_number ZT_PRIMARY_PORT "$ZT_PRIMARY_PORT" 1 65535
check_number ZT_SECONDARY_PORT "$ZT_SECONDARY_PORT" 0 65535
check_number ZT_TERTIARY_PORT "$ZT_TERTIARY_PORT" 0 65535
check_number ZT_MULTI_PATH_MODE "$ZT_MULTI_PATH_MODE" 0 99

if [ -n "$ZT_TCP_FALLBACK_RELAY" ]; then
  matches "$ZT_TCP_FALLBACK_RELAY" '[0-9a-fA-F.:]+/[0-9]{1,5}' ||
    die "ZT_TCP_FALLBACK_RELAY must look like ip/port, got '$ZT_TCP_FALLBACK_RELAY'"
fi

if [ -n "$ZT_DEVICEMAP" ]; then
  matches "$ZT_DEVICEMAP" '[A-Za-z0-9_.-]{1,15}' ||
    die "ZT_DEVICEMAP must be an interface name of up to 15 characters, got '$ZT_DEVICEMAP'"
fi

# Networks from the command line and the environment, without duplicates
set -f
NETWORKS=""
NETWORK_COUNT=0
for i in "$@" $ZEROTIER_JOIN_NETWORKS; do
  matches "$i" '[0-9a-fA-F]{16}' || die "Network ID must be 16 hexadecimal characters, got '$i'"
  case " $NETWORKS " in
    *" $i "*) ;;
    *)
      NETWORKS="${NETWORKS:+$NETWORKS }$i"
      NETWORK_COUNT=$((NETWORK_COUNT + 1))
      ;;
  esac
done
set +f

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

mkztfile() {
  file=$1
  mode=$2
  content=$3

  # No trailing newline: zerotier-cli sends the token file exactly as stored.
  # umask keeps the file private until its final mode is set.
  printf '%s' "$content" | sudo sh -c 'umask 077; cat > "$1"' sh "$ZT_HOME/$file"
  sudo chmod "$mode" "$ZT_HOME/$file"
  return 0
}

# Comma-separated list to a JSON array, ignoring blanks around the entries
json_list() {
  list=$1
  jq -cn --arg list "$list" '$list | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))'
  return $?
}

# Add one entry to the settings that are about to be merged into local.conf
add_setting() {
  key=$1
  value=$2
  PATCH=$(printf '%s' "$PATCH" | jq -c --arg key "$key" --argjson value "$value" '.[$key] = $value') ||
    die "Cannot set $key in local.conf"
  return 0
}

# Walk the binary layout of a ZeroTier planet (see node/World.hpp): type, id,
# timestamp, signing key, signature, then the roots and their endpoints.
# This rejects error pages and truncated downloads; it does not verify who
# signed the file.
valid_planet() {
  planet_file=$1
  od -An -v -tu1 "$planet_file" | awk '
    { for (i = 1; i <= NF; i++) b[n++] = $i }
    END {
      if (n < 179 || b[0] != 1) exit 1
      p = 177
      roots = b[p++]
      if (roots < 1 || roots > 4) exit 1
      for (r = 0; r < roots; r++) {
        if (b[p + 5] != 0) exit 1
        p += 70
        key = b[p++]
        if (key == 64) p += 64
        else if (key != 0) exit 1
        if (p >= n) exit 1
        endpoints = b[p++]
        if (endpoints > 32) exit 1
        for (e = 0; e < endpoints; e++) {
          type = b[p]
          if (type == 4) p += 7
          else if (type == 6) p += 19
          else if (type == 0) p += 1
          else exit 1
        }
        if (p > n) exit 1
      }
    }'
  return $?
}

# True while the process exists and has not already exited
running() {
  process=$1
  [ -d "/proc/$process" ] && ! grep -qs '^State:.*Z' "/proc/$process/status"
  return $?
}

terminate() {
  trap '' INT TERM
  if [ -n "$DAEMON_JOB" ]; then
    log "Stopping ZeroTier"
    pid=$(sudo cat "$ZT_HOME/zerotier-one.pid" 2>/dev/null)
    sudo kill -TERM "${pid:-$(pidof zerotier-one)}" 2>/dev/null
    wait "$DAEMON_JOB"
  fi
  exit 0
}

trap terminate INT TERM

sudo mkdir -p "$ZT_HOME/networks.d"

# ---------------------------------------------------------------------------
# local.conf: built completely in a temporary file, then written in one step
# ---------------------------------------------------------------------------

CONF=$(mktemp) || die "Cannot create a temporary file"

if [ "$ZT_OVERRIDE_LOCAL_CONF" = 'true' ] || ! sudo test -s "$ZT_HOME/local.conf"; then
  jq -n \
    --argjson primaryPort "${ZT_PRIMARY_PORT:-$DEFAULT_PRIMARY_PORT}" \
    --argjson portMappingEnabled "${ZT_PORT_MAPPING_ENABLED:-true}" \
    --argjson allowTcpFallbackRelay "${ZT_ALLOW_TCP_FALLBACK_RELAY:-true}" \
    '{settings: {primaryPort: $primaryPort, portMappingEnabled: $portMappingEnabled,
      softwareUpdate: "disable", allowTcpFallbackRelay: $allowTcpFallbackRelay}}' > "$CONF" ||
    die "Cannot generate local.conf"
else
  sudo cat "$ZT_HOME/local.conf" > "$CONF"
  jq -e 'type == "object"' "$CONF" > /dev/null 2>&1 ||
    die "$ZT_HOME/local.conf is not valid JSON. Fix it, or set ZT_OVERRIDE_LOCAL_CONF=true to regenerate it"
fi

PATCH='{}'

if [ -n "$ZT_INTERFACE_PREFIX_BLACKLIST" ]; then
  log_params "Interfaces to blacklist:" "$ZT_INTERFACE_PREFIX_BLACKLIST"
  add_setting interfacePrefixBlacklist "$(json_list "$ZT_INTERFACE_PREFIX_BLACKLIST")"
fi

if [ -n "$ZT_ALLOW_MANAGEMENT_FROM" ]; then
  log_params "Management networks:" "$ZT_ALLOW_MANAGEMENT_FROM"
  add_setting allowManagementFrom "$(json_list "$ZT_ALLOW_MANAGEMENT_FROM")"
fi

if [ -n "$ZT_BIND" ]; then
  log_params "IPs to bind instead of all interfaces:" "$ZT_BIND"
  add_setting bind "$(json_list "$ZT_BIND")"
fi

if [ -n "$ZT_TCP_FALLBACK_RELAY" ]; then
  log_params "TCP fallback relay:" "$ZT_TCP_FALLBACK_RELAY"
  add_setting tcpFallbackRelay "\"$ZT_TCP_FALLBACK_RELAY\""
fi

if [ -n "$ZT_FORCE_TCP_RELAY" ]; then
  log_params "Force TCP relay:" "$ZT_FORCE_TCP_RELAY"
  add_setting forceTcpRelay "$ZT_FORCE_TCP_RELAY"
fi

if [ -n "$ZT_SECONDARY_PORT" ]; then
  log_params "Secondary port:" "$ZT_SECONDARY_PORT"
  add_setting secondaryPort "$ZT_SECONDARY_PORT"
fi

if [ -n "$ZT_TERTIARY_PORT" ]; then
  log_params "Tertiary port:" "$ZT_TERTIARY_PORT"
  add_setting tertiaryPort "$ZT_TERTIARY_PORT"
fi

if [ -n "$ZT_ALLOW_SECONDARY_PORT" ]; then
  log_params "Allow secondary port:" "$ZT_ALLOW_SECONDARY_PORT"
  add_setting allowSecondaryPort "$ZT_ALLOW_SECONDARY_PORT"
fi

if [ -n "$ZT_MULTI_PATH_MODE" ]; then
  log_params "Multipath mode (not read by this ZeroTier version):" "$ZT_MULTI_PATH_MODE"
  add_setting multipathMode "$ZT_MULTI_PATH_MODE"
fi

if [ -n "$ZT_MULTICORE_ENABLED" ]; then
  log_params "Multicore (multithreading) support is provided:" "$ZT_MULTICORE_ENABLED"
  add_setting multicoreEnabled "$ZT_MULTICORE_ENABLED"
  if [ "$ZT_MULTICORE_ENABLED" = "true" ]; then
    # Only concurrency is derived here; cpuPinningEnabled is always forced to
    # false since pinning is experimental and easily counterproductive under
    # Docker's --cpuset-cpus/--cpus limits.
    CPUS=$(nproc)
    CONCURRENCY=$((CPUS / 2))
    if [ "$CONCURRENCY" -lt 1 ]; then
      CONCURRENCY=1
    fi
    log_params "Auto-calculated concurrency (half of $CPUS CPUs):" "$CONCURRENCY"
    add_setting concurrency "$CONCURRENCY"
    add_setting cpuPinningEnabled false
  fi
fi

NEWCONF=$(jq --argjson patch "$PATCH" '.settings += $patch' "$CONF") || die "Cannot update local.conf"
printf '%s\n' "$NEWCONF" | sudo tee "$ZT_HOME/local.conf" > /dev/null || die "Cannot write local.conf"
rm -f -- "$CONF"

# The port ZeroTier will really use, which may come from a stored local.conf
PORT=$(printf '%s' "$NEWCONF" | jq -r ".settings.primaryPort // $DEFAULT_PRIMARY_PORT")
if [ -n "$ZT_PRIMARY_PORT" ] && [ "$PORT" != "$ZT_PRIMARY_PORT" ]; then
  log "WARNING: ZT_PRIMARY_PORT=$ZT_PRIMARY_PORT is ignored, local.conf says $PORT. Set ZT_OVERRIDE_LOCAL_CONF=true to apply it"
fi

# ---------------------------------------------------------------------------
# Identity, networks, planet and device map
# ---------------------------------------------------------------------------

[ -z "$ZEROTIER_API_SECRET" ] || mkztfile authtoken.secret 0600 "$(printf '%s' "$ZEROTIER_API_SECRET" | tr -d '\r\n')"
[ -z "$ZEROTIER_IDENTITY_PUBLIC" ] || mkztfile identity.public 0644 "$ZEROTIER_IDENTITY_PUBLIC"
[ -z "$ZEROTIER_IDENTITY_SECRET" ] || mkztfile identity.secret 0600 "$ZEROTIER_IDENTITY_SECRET"

mkztfile zerotier-one.port 0600 "$PORT"

# Older images generated a script here
sudo rm -f -- "$ZT_HOME/checkhealth.sh" "$ZT_HOME/zerotier-one.pid"

if [ -n "$NETWORKS" ]; then
  log_params "Joining networks:" "$NETWORKS"
  for i in $NETWORKS; do
    log_detail_params "Configuring join:" "$i"
    sudo touch "$ZT_HOME/networks.d/${i}.conf"
  done
  # Read by healthcheck.sh
  printf '%s\n' $NETWORKS | sudo tee "$ZT_HOME/healthcheck.networks" > /dev/null
else
  sudo rm -f -- "$ZT_HOME/healthcheck.networks"
fi

if [ -n "$ZT_PLANET_URL_FILE" ]; then
  log_params "Downloading Custom Planet File from Controller URL:" "$ZT_PLANET_URL_FILE"
  tmpfile=$(mktemp) || die "Cannot create a temporary file"
  attempt=1
  max_attempts=4
  success=false

  # Extract hostname and port from the URL for use with --resolve
  zt_planet_host=$(echo "$ZT_PLANET_URL_FILE" | sed -E 's#^[a-zA-Z]+://([^:/]+).*#\1#')
  zt_planet_port=$(echo "$ZT_PLANET_URL_FILE" | sed -nE 's#^[a-zA-Z]+://[^:/]+:([0-9]+).*#\1#p')
  if [ -z "$zt_planet_port" ]; then
    case "$ZT_PLANET_URL_FILE" in
      http://*) zt_planet_port=80 ;;
      *) zt_planet_port=443 ;;
    esac
  fi

  # Resolve to an IPv4 address specifically, to avoid unreliable IPv6 paths
  # (some Docker DNS resolvers only return an AAAA record, and -4 alone does
  # not reliably prevent curl from taking that IPv6 path)
  zt_planet_ipv4=$(getent ahostsv4 "$zt_planet_host" 2>/dev/null | head -1 | awk '{print $1}')

  if [ -n "$zt_planet_ipv4" ]; then
    resolve_opts="--resolve ${zt_planet_host}:${zt_planet_port}:${zt_planet_ipv4}"
  else
    log_params "WARNING: Could not resolve an IPv4 address for" "$zt_planet_host, falling back to default resolution"
    resolve_opts="-4"
  fi

  while [ "$attempt" -le "$max_attempts" ]; do
    # Background and wait, so that a stop request is handled immediately
    curl -sL -f $resolve_opts --max-time 30 "$ZT_PLANET_URL_FILE" -o "$tmpfile" &
    if wait $! && valid_planet "$tmpfile"; then
      success=true
      break
    fi
    log_params "Planet file download failed or is not a planet file:" "attempt $attempt/$max_attempts"
    attempt=$((attempt + 1))
    if [ "$attempt" -le "$max_attempts" ]; then
      sleep 20 &
      wait $!
    fi
  done

  if [ "$success" = "true" ]; then
    sudo cp "$tmpfile" "$ZT_HOME/planet"
    sudo chmod 0644 "$ZT_HOME/planet"
    sudo chown zerotier:zerotier "$ZT_HOME/planet" 2>/dev/null || true
    log_params "Planet file updated successfully, size:" "$(wc -c < "$tmpfile") bytes"
  else
    log_params "WARNING: No valid planet file received, keeping existing file. Attempts:" "$max_attempts"
  fi
  rm -f -- "$tmpfile"
fi

if [ -n "$ZT_DEVICEMAP" ]; then
  if [ "$NETWORK_COUNT" -eq 1 ]; then
    log_params "Device name for the network:" "$NETWORKS=$ZT_DEVICEMAP"
    echo "$NETWORKS=$ZT_DEVICEMAP" | sudo tee "$ZT_HOME/devicemap" > /dev/null
  else
    log_params "WARNING: ZT_DEVICEMAP needs exactly one network, ignoring it. Networks listed:" "$NETWORK_COUNT"
  fi
fi

# ---------------------------------------------------------------------------
# Run ZeroTier. The container lives exactly as long as the daemon does.
# ---------------------------------------------------------------------------

sudo /usr/sbin/zerotier-one &
DAEMON_JOB=$!

while running "$DAEMON_JOB" && ! nc -z localhost "$PORT"; do
  sleep 0.2
done

if running "$DAEMON_JOB"; then
  # The control port opens slightly before the daemon writes its PID file
  sleep 1
  if running "$DAEMON_JOB"; then
    log_params "zerotier-cli info:" "$(sudo zerotier-cli info)"
  fi
fi

wait "$DAEMON_JOB"
code=$?
log_params "ERROR: ZeroTier stopped unexpectedly, exit code:" "$code" >&2
[ "$code" -ne 0 ] || code=1
exit "$code"
