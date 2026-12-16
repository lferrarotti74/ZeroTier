#!/bin/sh

ZT_HOME=/var/lib/zerotier-one
DEFAULT_PRIMARY_PORT=9993

# The port ZeroTier is using; written by the entrypoint and the daemon
PORT=$(sudo cat "$ZT_HOME/zerotier-one.port" 2>/dev/null)
PORT=${PORT:-${ZT_PRIMARY_PORT:-$DEFAULT_PRIMARY_PORT}}

# The local API must answer
if ! curl -s -o /dev/null --fail \
    -H "X-ZT1-Auth: $(sudo cat "$ZT_HOME/authtoken.secret")" \
    "http://localhost:$PORT/status"; then
    echo "ZeroTier API does not answer on port $PORT"
    exit 1
fi

# Every network configured at startup must be OK
result=0
for network in $(sudo cat "$ZT_HOME/healthcheck.networks" 2>/dev/null); do
    status=$(sudo zerotier-cli get "$network" status 2>&1)
    if [ "$status" != "OK" ]; then
        echo "Network $network: $status"
        result=1
    fi
done

exit $result
