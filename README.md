# ZeroTier-Docker

[![GitHub CI](https://github.com/lferrarotti74/ZeroTier/workflows/Build%20release%20image/badge.svg)](https://github.com/lferrarotti74/ZeroTier/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/lferrarotti74/ZeroTier)](https://github.com/lferrarotti74/ZeroTier/releases)
[![Docker Hub](https://img.shields.io/docker/pulls/lferrarotti74/zerotier)](https://hub.docker.com/r/lferrarotti74/zerotier)
[![Docker Image Size](https://img.shields.io/docker/image-size/lferrarotti74/zerotier/latest)](https://hub.docker.com/r/lferrarotti74/zerotier)
[![GitHub](https://img.shields.io/github/license/lferrarotti74/ZeroTier)](LICENSE)

<!-- SonarQube Badges -->
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=lferrarotti74_ZeroTier&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=lferrarotti74_ZeroTier)
[![Security Rating](https://sonarcloud.io/api/project_badges/measure?project=lferrarotti74_ZeroTier&metric=security_rating)](https://sonarcloud.io/summary/new_code?id=lferrarotti74_ZeroTier)
[![Maintainability Rating](https://sonarcloud.io/api/project_badges/measure?project=lferrarotti74_ZeroTier&metric=sqale_rating)](https://sonarcloud.io/summary/new_code?id=lferrarotti74_ZeroTier)
[![Reliability Rating](https://sonarcloud.io/api/project_badges/measure?project=lferrarotti74_ZeroTier&metric=reliability_rating)](https://sonarcloud.io/summary/new_code?id=lferrarotti74_ZeroTier)

A Docker container for [ZeroTier One](https://github.com/zerotier/ZeroTierOne), the smart programmable Ethernet switch for planet Earth. This container provides an easy way to run ZeroTier network nodes in containerized environments without needing to install ZeroTier directly on your host system.

## What is ZeroTier?

ZeroTier is a smart programmable Ethernet switch for planet Earth that allows all networked devices, VMs, containers, and applications to communicate as if they all reside in the same physical data center or cloud region.

Key features include:
- **Global Area Networking**: Connect devices anywhere in the world
- **End-to-End Encryption**: All traffic encrypted with keys you control
- **Peer-to-Peer**: Most traffic flows directly between devices
- **Software-Defined Networking**: Advanced enterprise SDN features
- **Cross-Platform**: Works on virtually any device or platform

## ⚠️ Important Licensing Information

This repository and the image it builds contain two differently licensed parts:

| Part | License |
|------|---------|
| Docker packaging (Dockerfile, scripts, workflows, documentation) | MIT, see [LICENSE](LICENSE) |
| ZeroTier One **v1.14.2**, compiled into the image | [Apache License 2.0](licenses/Apache-2.0.txt) |

ZeroTier released v1.14.2 under the Business Source License 1.1 with a change date of **2026-01-01**. From that date the [same license](https://github.com/zerotier/ZeroTierOne/blob/1.14.2/LICENSE.txt) places this version under Apache 2.0, so the earlier restrictions on hosted services, commercial products and government use no longer apply to it. The image includes both texts in `/usr/share/licenses/zerotier/`.

Third-party libraries bundled with ZeroTier and the Alpine packages in the image keep their own licenses.

**ZeroTier One v1.16.0 and later** are licensed differently, so check this before upgrading:
- Most of the code, including the normal client, is under the [Mozilla Public License 2.0](https://github.com/zerotier/ZeroTierOne/blob/main/LICENSE-MPL.txt)
- The controller and the rest of `nonfree/` are under a [source-available license](https://github.com/zerotier/ZeroTierOne/blob/main/nonfree/LICENSE.md) that is free for non-commercial use only; use by or for a business, government or non-profit organization counts as commercial
- A plain `make`, as used by this Dockerfile, does not build the controller

See also the [ZeroTier Pricing Page](https://www.zerotier.com/pricing/).

## Quick Start

### Pull the Docker Image

```bash
docker pull lferrarotti74/zerotier:latest
```

### Run the Container

```bash
# Run ZeroTier daemon
docker run -d --name zerotier-one --restart unless-stopped \
  --cap-add NET_ADMIN --cap-add SYS_ADMIN \
  --device /dev/net/tun \
  -p 9993:9993/udp \
  -v /var/lib/zerotier-one:/var/lib/zerotier-one \
  lferrarotti74/zerotier:latest

# Join a network
docker exec zerotier-one sudo zerotier-cli join <network-id>

# Check status
docker exec zerotier-one sudo zerotier-cli status
```

> **Always use `sudo` with `zerotier-cli`.** The container runs as the unprivileged `zerotier` user, and without `sudo` the command fails with `missing port and zerotier-one.port not found`.

Publishing UDP port 9993 is optional. It helps peers connect directly.

## Usage Examples

### Basic Network Operations

```bash
# List networks
docker exec zerotier-one sudo zerotier-cli listnetworks

# Leave a network
docker exec zerotier-one sudo zerotier-cli leave <network-id>

# Show peers
docker exec zerotier-one sudo zerotier-cli peers

# Show node identity and version
docker exec zerotier-one sudo zerotier-cli info
```

### Network Settings

```bash
# Read a setting
docker exec zerotier-one sudo zerotier-cli get <network-id> allowManaged

# Allow managed routes, global routes, or default route override
docker exec zerotier-one sudo zerotier-cli set <network-id> allowManaged=1
docker exec zerotier-one sudo zerotier-cli set <network-id> allowGlobal=1
docker exec zerotier-one sudo zerotier-cli set <network-id> allowDefault=1
```

### Using with Docker Compose

```yaml
services:
  zerotier:
    image: lferrarotti74/zerotier:latest
    container_name: zerotier-one
    restart: unless-stopped
    cap_add:
      - NET_ADMIN
      - SYS_ADMIN
    devices:
      - /dev/net/tun
    ports:
      - "9993:9993/udp"
    volumes:
      - zerotier-data:/var/lib/zerotier-one
    environment:
      - ZEROTIER_JOIN_NETWORKS=<your-network-id>

volumes:
  zerotier-data:
```

```bash
docker compose up -d
```

### Interactive Usage

```bash
docker exec -it zerotier-one /bin/sh
sudo zerotier-cli listnetworks
```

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
| `ZT_MULTICORE_ENABLED` | `true` / `false` | Multi-core packet processing, see [below](#multithreading-multi-core-packet-processing). |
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

## Network Requirements

- `NET_ADMIN` and `SYS_ADMIN` capabilities
- Access to the `/dev/net/tun` device
- Persistent storage for the ZeroTier identity and configuration
- Internet connectivity for initial peer discovery

## Building from Source

To build the Docker image yourself:

```bash
git clone https://github.com/lferrarotti74/ZeroTier.git
cd ZeroTier
docker build -t zerotier-docker .
```

## Documentation

- **[Contributing Guidelines](CONTRIBUTING.md)** - How to contribute to the project
- **[Code of Conduct](CODE_OF_CONDUCT.md)** - Community standards and behavior expectations
- **[Security Policy](SECURITY.md)** - How to report security vulnerabilities
- **[Changelog](CHANGELOG.md)** - Version history and release notes
- **[Maintainers](MAINTAINERS.md)** - Project governance and maintainer information
- **[Authors](AUTHORS.md)** - Contributors and acknowledgments

## Contributing

We welcome contributions from the community! Please read our [Contributing Guidelines](CONTRIBUTING.md) before submitting pull requests.

- **Bug Reports**: Use GitHub issues with detailed information
- **Feature Requests**: Propose enhancements via GitHub issues
- **Code Contributions**: Fork, create feature branch, and submit PR
- **Documentation**: Help improve docs and examples

Please follow our [Code of Conduct](CODE_OF_CONDUCT.md) in all interactions.

## Support

For issues related to this Docker container, please open an issue on [GitHub](https://github.com/lferrarotti74/ZeroTier/issues).

For ZeroTier-specific support, please refer to:
- [ZeroTier Documentation](https://docs.zerotier.com/)
- [ZeroTier Community Forum](https://discuss.zerotier.com/)
- [Original ZeroTier Repository](https://github.com/zerotier/ZeroTierOne)

## License

The Docker packaging in this repository is licensed under the MIT License, see [LICENSE](LICENSE).

The image also contains ZeroTier One 1.14.2, which is licensed under the Apache License 2.0 since 2026-01-01. See [Important Licensing Information](#%EF%B8%8F-important-licensing-information).

## Related Links

- **[Original ZeroTier Repository](https://github.com/zerotier/ZeroTierOne)** - The source ZeroTier One project
- **[ZeroTier Official Website](https://www.zerotier.com/)** - Official ZeroTier website and services
- **[ZeroTier Documentation](https://docs.zerotier.com/)** - Comprehensive ZeroTier documentation
- **[ZeroTier Pricing](https://www.zerotier.com/pricing/)** - Licensing and pricing information
- **[Docker Hub Repository](https://hub.docker.com/r/lferrarotti74/zerotier)** - Pre-built Docker images

## Acknowledgments

This Docker container is based on [ZeroTier One](https://github.com/zerotier/ZeroTierOne) by ZeroTier, Inc.

Special thanks to the ZeroTier team for creating this amazing networking solution that makes global area networking accessible to everyone.