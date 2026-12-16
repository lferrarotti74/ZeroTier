#!/usr/bin/env bash
# Container tests for scripts/entrypoint.sh and scripts/healthcheck.sh.
#
# Runs offline: containers get no network, and the networks they join are
# created on a controller inside the container itself. Nothing is registered
# anywhere and everything is removed at the end.
#
# Usage: tests/run.sh            (IMAGE=<image> to choose the image)
# Needs Docker and /dev/net/tun on the host.

set -u

IMAGE=${IMAGE:-lferrarotti74/zerotier:latest}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PREFIX=zt-test-$$
Z=/var/lib/zerotier-one
WORK=$(mktemp -d)
PASSED=0
FAILED=0

# The scripts under test replace the ones built into the image
install -m 755 "$ROOT/scripts/entrypoint.sh" "$ROOT/scripts/healthcheck.sh" "$WORK/"

cleanup() {
  docker ps -aq --filter "name=$PREFIX-" | xargs -r docker rm -f >/dev/null
  docker volume ls -q --filter "name=$PREFIX-" | xargs -r docker volume rm >/dev/null
  rm -rf "$WORK"
}
trap cleanup EXIT

# Fetch the image once: without it every test would fail for the same reason
if ! docker image inspect "$IMAGE" >/dev/null 2>&1 && ! docker pull -q "$IMAGE" >/dev/null; then
  echo "Cannot get the image $IMAGE, no tests were run" >&2
  exit 1
fi

# start <name> [docker options...] [-- container arguments...]
start() {
  local name=$1 opts=() network=(--network none) option
  shift
  while [[ $# -gt 0 ]]; do
    option=$1
    shift
    [[ "$option" == "--" ]] && break
    [[ "$option" == "--network" ]] && network=()
    opts+=("$option")
  done
  docker run -d --name "$PREFIX-$name" "${network[@]}" \
    --cap-add NET_ADMIN --cap-add SYS_ADMIN --device /dev/net/tun \
    -v "$WORK/entrypoint.sh:/entrypoint.sh:ro" -v "$WORK/healthcheck.sh:/healthcheck.sh:ro" \
    "${opts[@]}" "$IMAGE" "$@" >/dev/null
}

in_c() { local name=$1; shift; docker exec "$PREFIX-$name" sh -c "$*"; }
logs() { local name=$1; docker logs "$PREFIX-$name" 2>&1; }
status() { local name=$1; docker inspect -f '{{.State.Status}}' "$PREFIX-$name"; }
code() { local name=$1; docker inspect -f '{{.State.ExitCode}}' "$PREFIX-$name"; }
remove() { local name=$1; docker rm -f "$PREFIX-$name" >/dev/null; }
healthy() { local name=$1; in_c "$name" /healthcheck.sh >/dev/null 2>&1; }
setting() { local name=$1 key=$2; in_c "$name" "sudo cat $Z/local.conf" | jq -c ".settings.$key"; }

# wait_for <seconds> <command...>
wait_for() {
  local end=$((SECONDS + $1))
  shift
  until "$@" >/dev/null 2>&1; do
    [[ $SECONDS -lt $end ]] || return 1
    sleep 0.5
  done
}
ready() { local name=$1; logs "$name" | grep -q 'zerotier-cli info:'; }
exited() { local name=$1; [[ "$(status "$name")" == "exited" ]]; }

check() {
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then
    PASSED=$((PASSED + 1))
    echo "  ok    $label"
  else
    FAILED=$((FAILED + 1))
    echo "  FAIL  $label"
  fi
}
is() { local actual=$1 expected=$2; [[ "$actual" == "$expected" ]]; }

# create_network <name> <port> <suffix>: network on the container's own controller
create_network() {
  local name=$1 port=$2 suffix=$3 id auth
  id=$(in_c "$name" 'sudo zerotier-cli info' | awk '{print $3}')
  auth="X-ZT1-Auth: $(in_c "$name" "sudo cat $Z/authtoken.secret")"
  in_c "$name" "curl -sf -H '$auth' -d '{\"private\":true,\"v4AssignMode\":{\"zt\":true}}' http://localhost:$port/controller/network/$id$suffix" >/dev/null
  echo "$id$suffix"
}

authorize() {
  local name=$1 port=$2 network=$3 id auth
  id=${network:0:10}
  auth="X-ZT1-Auth: $(in_c "$name" "sudo cat $Z/authtoken.secret")"
  in_c "$name" "curl -sf -H '$auth' -d '{\"authorized\":true}' http://localhost:$port/controller/network/$network/member/$id" >/dev/null
}

echo "Invalid values stop the container and leave stored settings alone"
docker volume create "$PREFIX-conf" >/dev/null
start good -v "$PREFIX-conf:$Z" -e ZT_INTERFACE_PREFIX_BLACKLIST=veth
wait_for 30 ready good
remove good
for bad in ZT_ALLOW_SECONDARY_PORT=True ZT_PRIMARY_PORT=abc ZT_SECONDARY_PORT=70000 \
  ZT_TCP_FALLBACK_RELAY=nonsense 'ZEROTIER_JOIN_NETWORKS=$(id>/tmp/pwned)' ZT_DEVICEMAP=a-very-long-interface-name; do
  start bad -v "$PREFIX-conf:$Z" -e "$bad"
  wait_for 20 exited bad
  check "rejects $bad" is "$(status bad) $(code bad)" "exited 1"
  remove bad
done
start bad -v "$PREFIX-conf:$Z"
wait_for 30 ready bad
check "local.conf kept after rejected values" is "$(setting bad interfacePrefixBlacklist)" '["veth"]'
in_c bad "echo broken | sudo tee $Z/local.conf"
remove bad
start bad -v "$PREFIX-conf:$Z"
wait_for 20 exited bad
check "refuses a corrupt local.conf" is "$(code bad)" 1
remove bad
start bad -v "$PREFIX-conf:$Z" -e ZT_OVERRIDE_LOCAL_CONF=true
check "override regenerates a corrupt local.conf" wait_for 30 ready bad
remove bad

echo "Settings"
start set -e "ZT_INTERFACE_PREFIX_BLACKLIST=lo, veth," -e ZT_FORCE_TCP_RELAY=false \
  -e ZT_TCP_FALLBACK_RELAY=192.0.2.1/443 -e ZT_MULTICORE_ENABLED=true -e ZT_PRIMARY_PORT=19993
wait_for 30 ready set
check "blanks in lists are ignored" is "$(setting set interfacePrefixBlacklist)" '["lo","veth"]'
check "relay settings are written" is "$(setting set forceTcpRelay) $(setting set tcpFallbackRelay)" 'false "192.0.2.1/443"'
check "multicore adds concurrency" test "$(setting set concurrency)" -ge 1
check "custom port is used and healthy" healthy set
remove set

docker volume create "$PREFIX-port" >/dev/null
start port -v "$PREFIX-port:$Z"
wait_for 30 ready port
remove port
start port -v "$PREFIX-port:$Z" -e ZT_PRIMARY_PORT=19993
check "changed port without override still starts" wait_for 30 ready port
check "... and warns about it" sh -c "docker logs $PREFIX-port 2>&1 | grep -q 'ZT_PRIMARY_PORT=19993 is ignored'"
check "... and is healthy on the stored port" healthy port
remove port

echo "API secret"
start secret -e ZEROTIER_API_SECRET=testtoken0123456789
wait_for 30 ready secret
check "zerotier-cli accepts the supplied secret" in_c secret 'sudo zerotier-cli info | grep -q "^200"'
check "healthy with the supplied secret" healthy secret
remove secret

echo "Daemon supervision"
start run
wait_for 30 ready run
in_c run "sudo kill -9 \$(sudo cat $Z/zerotier-one.pid)"
check "container exits when the daemon dies" wait_for 20 exited run
check "... with a failure code" test "$(code run)" -ne 0
remove run

start run -e ZEROTIER_IDENTITY_PUBLIC=garbage -e ZEROTIER_IDENTITY_SECRET=garbage
check "container exits when the daemon cannot start" wait_for 30 exited run
remove run

start first -e ZT_PRIMARY_PORT=19993
wait_for 30 ready first
start second --network "container:$PREFIX-first" -e ZT_PRIMARY_PORT=19993
check "container exits when the port is taken" wait_for 30 exited second
remove second
remove first

start run
wait_for 30 ready run
docker stop -t 30 "$PREFIX-run" >/dev/null
check "docker stop exits cleanly" is "$(code run)" 0
check "... after the daemon shut down" sh -c "! docker cp $PREFIX-run:$Z/zerotier-one.pid '$WORK/pid'"
remove run

echo "Planet file"
docker run --rm --network none --entrypoint sh "$IMAGE" -c 'cd /tmp; timeout 3 sudo /usr/sbin/zerotier-one -p19993 /tmp/h >/dev/null 2>&1; sudo cat /tmp/h/planet' >"$WORK/planet.good"
head -c 300 /dev/zero | tr '\0' x >"$WORK/planet.junk"
head -c 200 "$WORK/planet.good" >"$WORK/planet.short"
chmod 644 "$WORK"/planet.*
start planet -v "$WORK/planet.good:/tmp/planet:ro" -e ZT_PLANET_URL_FILE=file:///tmp/planet
wait_for 30 ready planet
check "accepts a real planet file" sh -c "docker logs $PREFIX-planet 2>&1 | grep -q 'updated successfully'"
remove planet
for kind in junk short; do
  start planet -v "$WORK/planet.$kind:/tmp/planet:ro" -e ZT_PLANET_URL_FILE=file:///tmp/planet
  check "rejects a $kind planet file" wait_for 90 sh -c "docker logs $PREFIX-planet 2>&1 | grep -q 'keeping existing file'"
  check "... and still starts" wait_for 30 ready planet
  remove planet
done

echo "Networks"
docker volume create "$PREFIX-net" >/dev/null
start net -v "$PREFIX-net:$Z" -e ZT_PRIMARY_PORT=19993
wait_for 30 ready net
A=$(create_network net 19993 aaaaaa)
B=$(create_network net 19993 bbbbbb)
remove net

start net -v "$PREFIX-net:$Z" -e ZT_PRIMARY_PORT=19993 -e "ZEROTIER_JOIN_NETWORKS=$A" -e ZT_DEVICEMAP=ztest0
wait_for 30 ready net
check "unhealthy until authorized" sh -c "! docker exec $PREFIX-net /healthcheck.sh"
authorize net 19993 "$A"
check "healthy once authorized" wait_for 60 healthy net
check "device name applied" in_c net 'ip link show ztest0'
docker restart "$PREFIX-net" >/dev/null
check "healthy after a restart" wait_for 60 healthy net
remove net

start net -v "$PREFIX-net:$Z" -e ZT_PRIMARY_PORT=19993 -e "ZEROTIER_JOIN_NETWORKS=$A $B" -e ZT_DEVICEMAP=ztest0
wait_for 30 ready net
authorize net 19993 "$B"
check "two networks: healthy when both are OK" wait_for 60 healthy net
check "two networks: ZT_DEVICEMAP is ignored with a warning" sh -c "docker logs $PREFIX-net 2>&1 | grep -q 'needs exactly one network'"
remove net

start args -- 1111111111111111 2222222222222222
wait_for 30 ready args
check "two network arguments are both joined" is "$(in_c args "sudo ls $Z/networks.d" | tr '\n' ' ')" "1111111111111111.conf 2222222222222222.conf "
check "... and both are health checked" sh -c "docker exec $PREFIX-args /healthcheck.sh | grep -c '^Network ' | grep -qx 2"
remove args

echo
echo "$PASSED passed, $FAILED failed"
[[ "$FAILED" -eq 0 ]]
