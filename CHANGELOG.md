# Changelog

All notable changes to the ZeroTier-Docker project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Initial project documentation structure
- Comprehensive contribution guidelines
- Maintainer governance documentation
- Author attribution system
- ZeroTier One v1.14.2 integration
- Multi-architecture support (amd64, arm64, armv7)
- Licensing information for ZeroTier versions
- `ZT_MULTICORE_ENABLED` environment variable to enable ZeroTier's multi-core
  packet processing (multithreading). When set to `true`, `concurrency` is
  auto-calculated as half of the CPUs reported in the container (via
  `nproc`, minimum 1) and `cpuPinningEnabled` is always forced to `false`
- Docker Hub overview (`DOCKERHUB.md`), published automatically from `main`
- Documentation of all environment variables and known limitations
- Daily rebuild when the Alpine base image changes
- Images for 386, arm/v6, riscv64, ppc64le and s390x
- Container tests for the entrypoint and health check (`tests/run.sh`)

### Changed
- Invalid variable values now stop the container instead of being written to `local.conf`
- The container exits when the ZeroTier daemon exits, so restart policies apply
- Networks passed as arguments are included in the health check
- `ZT_TCP_FALLBACK_RELAY` and `ZT_FORCE_TCP_RELAY` replace values already in `local.conf`
- Updated project documentation to follow community standards
- Migrated from LibHdHomerun to ZeroTier One
- Documentation-only changes no longer build the image

### Deprecated

### Removed

### Fixed
- A bad planet download no longer replaces the existing planet file
- An invalid value can no longer empty `local.conf`
- `ZEROTIER_API_SECRET` no longer makes `zerotier-cli` return `401`
- Several networks are joined and health checked correctly
- `docker stop` lets ZeroTier shut down cleanly
- CLI examples now use `sudo`; without it `zerotier-cli` fails in the container
- Docker Compose example now uses `ZEROTIER_JOIN_NETWORKS`
- Project documents no longer refer to LibHdHomerun
- Licensing statements distinguish the MIT packaging from ZeroTier One
- Licensing statements now say that ZeroTier One 1.14.2 is under Apache 2.0:
  its Business Source License 1.1 reached the change date on 2026-01-01
- Corrected the license notes for ZeroTier One 1.16.0 and later
- The image license label is `MIT AND Apache-2.0` and the source label points to
  this repository
- The image ships ZeroTier's license files in `/usr/share/licenses/zerotier/`
- Startup messages no longer begin with a carriage return, so journald-based log
  viewers such as VyOS `show container log` no longer show them as `blob data`

### Security
- Network IDs are validated; a crafted value could previously run commands as root

## [v2025.01.21] - 2025-01-21

### Added
- Docker image for ZeroTier One v1.14.2
- Multi-architecture support (amd64, amd64/v2, amd64/v3, arm64, armv7)
- Automated CI/CD pipeline with GitHub Actions
- Docker Scout security scanning
- SonarQube code quality analysis
- Dependabot dependency management
- BSL v1.1 License compliance

### Documentation
- README with ZeroTier usage instructions
- Docker Hub integration
- Build and deployment workflows
- Licensing considerations for v1.16.0 upgrade path

### Important Notes
- **Licensing**: Based on ZeroTier One v1.14.2 under BSL v1.1
- **Future Versions**: v1.16.0+ will have additional commercial restrictions for controller functionality
- **Non-Commercial Use**: Remains free for businesses, academic institutions, and personal use

---

## Release Notes Guidelines

### Version Format
- **vYYYY.MM.DD** (e.g., v2025.01.21)
- Date-based versioning for Docker images
- Optional semantic versioning for major releases

### Change Categories
- **Added**: New features
- **Changed**: Changes in existing functionality
- **Deprecated**: Soon-to-be removed features
- **Removed**: Removed features
- **Fixed**: Bug fixes
- **Security**: Security improvements
- **Documentation**: Documentation updates

### Entry Format
- Use present tense ("Add feature" not "Added feature")
- Reference issues/PRs when applicable: `- Fix memory leak (#123)`
- Credit contributors: `- Add ARM support (@contributor)`

### Release Process
1. Update CHANGELOG.md with new version
2. Update version in relevant files
3. Create GitHub release with changelog excerpt
4. Tag release following semver

---

## Contributors

Thanks to all contributors who help improve this project:

- **Luca Ferrarotti** (@lferrarotti74) - Project Creator & Maintainer

*Contributors are automatically added when they make their first contribution.*

---

**Note**: Dates use YYYY-MM-DD format. Unreleased changes are tracked at the top.