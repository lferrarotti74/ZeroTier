# ZeroTier One

A multi-architecture container image for [ZeroTier One](https://github.com/zerotier/ZeroTierOne), the smart programmable Ethernet switch for planet Earth. Run a ZeroTier node without installing ZeroTier on the host.

Source and full documentation:
**[https://github.com/lferrarotti74/ZeroTier](https://github.com/lferrarotti74/ZeroTier)**

## 🔧 Quick Start

```bash
docker run -d --name zerotier-one --restart unless-stopped \
  --cap-add NET_ADMIN --cap-add SYS_ADMIN \
  --device /dev/net/tun \
  -p 9993:9993/udp \
  -v zerotier-data:/var/lib/zerotier-one \
  lferrarotti74/zerotier:latest

docker exec zerotier-one sudo zerotier-cli join <network-id>
docker exec zerotier-one sudo zerotier-cli status
```

**Always use `sudo` with `zerotier-cli`:** the container runs as an unprivileged user.

## Configuration

All variables are optional. An invalid value stops the container with an error before anything is changed.

### Joining Networks and Node Identity

| Variable | Description |
|----------|-------------|
| `ZEROTIER_JOIN_NETWORKS` | Space-separated network IDs (16 hexadecimal characters) to join at startup. |
| `ZEROTIER_API_SECRET` | Written to `authtoken.secret`, the local API token. |
| `ZEROTIER_IDENTITY_PUBLIC` | Written to `identity.public`. Set together with the secret part. |
| `ZEROTIER_IDENTITY_SECRET` | Written to `identity.secret`. Set together with the public part. |

The three secret and identity variables overwrite the files on every start. Values passed as environment variables are visible in `docker inspect`.

Network IDs can also be passed as container arguments:

```bash
docker run -d ... lferrarotti74/zerotier:latest <network-id> [<network-id>...]
```

### `local.conf` Settings

The entrypoint writes these to [`local.conf`](https://docs.zerotier.com/config/#local-configuration-options) before starting ZeroTier.

**Applied only when `local.conf` is generated** (first start, or `ZT_OVERRIDE_LOCAL_CONF=true`):

| Variable | Default | Description |
|----------|---------|-------------|
| `ZT_PRIMARY_PORT` | `9993` | Primary UDP/TCP port. Adjust the published port to match. |
| `ZT_PORT_MAPPING_ENABLED` | `true` | Use uPnP/NAT-PMP port mapping. |
| `ZT_ALLOW_TCP_FALLBACK_RELAY` | `true` | Allow relaying over TCP when UDP is blocked. |
| `ZT_OVERRIDE_LOCAL_CONF` | unset | `true` regenerates `local.conf` on every start, **discarding manual edits**. |

**Applied on every start:**

| Variable | Value | Description |
|----------|-------|-------------|
| `ZT_SECONDARY_PORT` | port number | Secondary port. |
| `ZT_TERTIARY_PORT` | port number | Tertiary port. |
| `ZT_ALLOW_SECONDARY_PORT` | `true` / `false` | Enable or disable the secondary port. |
| `ZT_BIND` | comma-separated IPs | Bind only these addresses instead of all interfaces. |
| `ZT_ALLOW_MANAGEMENT_FROM` | comma-separated CIDRs | Networks allowed to reach the local management API. |
| `ZT_INTERFACE_PREFIX_BLACKLIST` | comma-separated prefixes | Interfaces ZeroTier must not use, e.g. `docker,veth`. |
| `ZT_TCP_FALLBACK_RELAY` | `ip/port` | Custom TCP fallback relay. |
| `ZT_FORCE_TCP_RELAY` | `true` / `false` | Force traffic through the TCP relay. |
| `ZT_MULTICORE_ENABLED` | `true` / `false` | Multi-core packet processing, see [below](https://github.com/lferrarotti74/ZeroTier#multithreading-multi-core-packet-processing). |
| `ZT_MULTI_PATH_MODE` | number | Writes `multipathMode`. **No effect:** ZeroTier 1.14.2 does not read this setting. |

`local.conf` persists in the data volume:
- Removing a variable does not remove its setting.
- To change a generation-only value, or to drop a setting, start once with `ZT_OVERRIDE_LOCAL_CONF=true`.
- If the stored `local.conf` is not valid JSON, the container stops instead of overwriting it.

### Other Settings

| Variable | Description |
|----------|-------------|
| `ZT_PLANET_URL_FILE` | URL of a custom `planet` file, e.g. from a private controller. Downloaded on every start with up to 4 attempts. If none returns a well-formed planet file, the existing file is kept. The signature is not verified, so use an `https` URL you trust. |
| `ZT_DEVICEMAP` | Interface name for the joined network (up to 15 characters). Applied only when exactly one network is listed, otherwise ignored with a warning. |

### Multithreading (Multi-core Packet Processing)

ZeroTier One supports a beta multi-core packet processing mode (Linux/FreeBSD
only). It's disabled by default and mostly benefits LAN throughput.

With `ZT_MULTICORE_ENABLED=true` the entrypoint also:
- Sets `concurrency` to half of the CPUs reported by `nproc` (minimum 1)
- Forces `cpuPinningEnabled` to `false` (CPU pinning is experimental and can
  be counterproductive if the container is limited via `--cpuset-cpus` or
  `--cpus`)

See the [official multithreading documentation](https://docs.zerotier.com/multithreading/).

## Health Check and Lifecycle

The image checks every 60 seconds that the local API answers and that every network given at startup reports `OK`, so the container stays unhealthy until the node is authorized. Networks joined later with `zerotier-cli join` are not checked.

The container stops when ZeroTier stops, so use a restart policy such as `--restart unless-stopped`.

Removing a network from `ZEROTIER_JOIN_NETWORKS` does not leave it, because the data volume keeps it. Leave it with `sudo zerotier-cli leave <network-id>`. The device map also persists in the volume.

## 🏷️ Tags

- `1.14.2` - the ZeroTier One version; rebuilt when the Alpine base image changes
- `latest` - the most recent build

Also published to `ghcr.io/lferrarotti74/zerotier`.

## 📈 Supported Architectures

`amd64`, `amd64/v2`, `amd64/v3`, `386`, `arm/v6`, `arm/v7`, `arm64/v8`, `riscv64`, `ppc64le`, `s390x`

## ⚖️ License

The Docker packaging is MIT licensed. ZeroTier One 1.14.2 inside the image is licensed under the Apache License 2.0: it was released under the Business Source License 1.1, which [changed to Apache 2.0](https://github.com/zerotier/ZeroTierOne/blob/1.14.2/LICENSE.txt) on 2026-01-01. Both texts are in `/usr/share/licenses/zerotier/`.
