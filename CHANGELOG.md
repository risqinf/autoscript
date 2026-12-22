# Changelog

All notable changes to this project are documented here.
This project adheres to [Semantic Versioning](https://semver.org/).

## Version Index

| Version | Date | Headline |
|---|---|---|
| [5.7.0](#570---2026-12-22) | 2026-12-22 | UDP Request (SocksIP) optional engine + SlowDNS/DNSTT for Xray accounts |
| [5.6.4](#564---2026-11-28) | 2026-11-28 | Dual SlowDNS core selector (DNSTT vs ePro Dev Core) |
| [5.6.3](#563---2026-11-15) | 2026-11-15 | Telegram lifecycle notifications, 15-minute auto-unban, burst hardening |
| [5.6.2](#562---2026-11-08) | 2026-11-08 | RDNS hardening: collision-free ports, active diagnostics, 1-click presets |
| [5.6.1](#561---2026-11-06) | 2026-11-06 | Native SmartDNS / RDNS split routing, CDN direct bypass, safe updater |
| [5.6.0](#560---2026-11-02) | 2026-11-02 | Prebuilt static binaries, EL9/EL10 support, zero-downtime burst engine |
| [5.5.0](#550---2026-11-02) | 2026-11-02 | SSH all-protocol quota, deep telemetry, 5-layer API security, EL9 tuning |
| [5.4.0](#540---2026-09-13) | 2026-09-13 | RDNS mTLS stealth client, TUI, CLI engine, rule presets |
| [5.3.0](#530---2026-09-10) | 2026-09-10 | NoobzVPN CLI alignment, xp-noobz, SSH recovery API, backup/restore `/etc/api` |
| [5.2.0](#520---2026-09-10) | 2026-09-10 | SQLite `noobz` protocol CHECK migration |
| [5.1.0](#510---2026-09-10) | 2026-09-10 | NoobzVPN TLS schema + SlowDNS UI polish |
| [5.0.0](#500---2026-09-10) | 2026-09-10 | NoobzVPN, SlowDNS (DNSTT), full Xray transport matrix, Go REST API |
| [4.0.0](#400---2026-09-10) | 2026-09-10 | SlowDNS integration, Go API parity, multi-transport (XHTTP/HU/gRPC) |
| [0.3.0](#030---2026-08-30) | 2026-08-30 | Squid proxy, Go API scaffolding, release workflow, live stats |
| [0.3.0-beta](#030-beta---2026-08-01) | 2026-08-01 | Cloud Vault, multi-method backup, bandwidth monitor, systemd timers |
| [0.2.0-beta](#020-beta---2026-06-10) | 2026-06-10 | SSH-SSL/SNI on 443, Telegram menu, status page, UI overhaul |
| [0.1.0-beta](#010-beta---2026-06-10) | 2026-06-10 | First public beta: SQLite core, JSON Xray config, SSH-WS, monitors |

## [5.7.0] - 2026-12-22

Optional UDP Request (SocksIP) engine and SlowDNS/DNSTT for all Xray accounts: **Release 5.7.0**.

### Added
- **UDP Request (SocksIP) Management Layer (`scripts/system/udp-request.sh`, `scripts/menu/menu-udp-request.sh`, `menu-ssh` option 12)**:
  - Official SocksIP `bin-urqst` engine vendored in our own repo (`bin/udp-request-linux-amd64` + `.sha256`, published as a release asset) and SHA-256 pinned (`b5d5df81...563`) — no third-party link is fetched; local mirror at `/usr/local/share/autoscript/bin/udp-request-linux-amd64` supported.
  - **Default OFF**: install writes binary, exclude list and dependency (`libxcrypt-compat`) only — no systemd unit, no open firewall port, nothing listening until `udp-request enable`.
  - Runs with `-mode=system` (PAM) against existing SSH accounts, listener `:36712/udp`, tun-based with `-ip`, `-net`, `-exclude` derived from the default route.
  - Default exclude list protects every existing UDP service: `53, 5300, 5301, 5302, 5303, 443, 8443, 1194, 2200, 7100, 7200, 7300, 51820`.
  - CLI: `udp-request install|enable|disable|start|stop|restart|exclude|info|uninstall`; interactive menu shows installed/enabled status, port, auth mode and exclude list.
  - Info surfaced in SSH account output (CLI + Telegram) and the Go API (`/api/system/slowdns`, `/api/system/ports`, `/api/system/services`).
  - Firewall port `36712/udp` is opened only while `/etc/udp-request/enabled` exists (`fix-firewall.sh` gate).
- **SlowDNS / DNSTT for Xray accounts (VLESS, VMESS, Trojan)**:
  - Three loopback raw-TCP Xray inbounds (`vless-dnstt :10091`, `vmess-dnstt :10092`, `trojan-dnstt :10093`), added idempotently by `slowdns xray-enable` with clients cloned from each protocol's `-ws` inbound so every existing account inherits; later create/delete/suspend paths cover the new inbounds automatically.
  - Per-protocol `dnstt-server` instances bound to `127.0.0.1:5301/5302/5303`, each with its own NS subdomain (`vless.<domain>`, `vmess.<domain>`, `trojan.<domain>`), sharing the existing keypair.
  - New Python3 asyncio **QNAME demuxer** (`scripts/system/dnstt-demux.py`, `dnstt-demux.service`) owns `:53/udp`, routes by QNAME suffix (longest match) to the matching backend and defaults to 127.0.0.1:5300 for SSH; the legacy `53 -> 5300` iptables/firewalld redirect is removed while the demuxer is installed and restored on uninstall.
  - `slowdns xray-enable|xray-disable|xray-info`; `menu-slowdns` options 8/9/10.
  - Per-protocol DNSTT nameserver + public key shown in Xray account output (CLI + Telegram) and SSH account output.
- **Status & lifecycle integration**:
  - `status.sh`: `dnstt-demux`, `slowdns-vless`, `slowdns-vmess`, `slowdns-trojan`, `udp-request` rows (hidden when uninstalled).
  - `menu-system` restart-all covers the new units; `uninstall.sh` removes all new units, binaries (`dnstt-demux.py`, `udp-request`), configs, firewall port and command links.
  - Go API: new `AllowedManagedServices` entries, service-status rows with ports, `PortInfo.slowdns_xray` / `PortInfo.udp_request`, and extended `GET /api/system/slowdns` (`demux_status`, `xray.{vless,vmess,trojan}`, `udp_request_status`, `udp_request_port`); `docs/API.md` and `docs/openapi.json` updated.

### Changed
- `install.sh`, `update.sh` and `scripts/system/update.sh` install `dnstt-demux.py`.
- `VERSION` bumped to 5.7.0; stale 5.6.1 version strings synced (`install.sh`, `update.sh`, `scripts/system/update.sh`, `scripts/menu/menu.sh`, Go `AppVersion`/`Version`, README, API docs).
- CHANGELOG completed and re-indexed for every release from `v0.1.0-beta` to `v5.7.0` (adds the previously missing `v4.0.0` and `v0.3.0` entries).

## [5.6.4] - 2026-11-28

Dual SlowDNS Core Selector (Core Build Sendiri DNSTT vs ePro Dev Core): **Release 5.6.4**.

### Added
- **Dual SlowDNS Core Selector (`slowdns` & `menu-slowdns`)**:
  - Interactive and CLI core selection during `slowdns install` (`dnstt` / `epro`) and zero-downtime `slowdns switch-core` that preserves `/etc/slowdns/server.key`, `/etc/slowdns/server.pub`, and `/etc/slowdns/nameserver`.
  - Bundled SHA-256-verified **ePro Dev SlowDNS core** (`bin/slowdns-epro-linux-amd64.tar.gz`) with `-record-type auto` support for HTTP Custom modes (`TXT`, `NULL`, `ST`, `FT`, `RX`, `VX`).
  - Updated `menu-slowdns` to display active core and added option `5) Switch SlowDNS Core`, plus `slowdns*` process matching in `cek-ssh`.

## [5.6.3] - 2026-11-15

Enterprise Real-time Telegram Notifications, 15-Minute Auto-Unban Engine, and High-Concurrency Burst Hardening: **Release 5.6.3**.

### Added
- **Real-Time Telegram Notification Engine (`service.TelegramNotifier`)**:
  - Full automated lifecycle notifications sent to configured Telegram bot and admin chat:
    - **Account Created**: protocol, username, quota, limit IP, expiry timestamp, and creator (CLI, Flash-Sale Bulk, or API).
    - **Account Deleted**: immediate notification upon deletion via CLI or API.
    - **Account Suspended / Banned**: alerts with clear contextual reason descriptions (Multi-Device IP Limit exceeded, Bandwidth Quota exhausted, or expired).
    - **Account Unbanned / Recovered**: alerts when accounts are restored manually or automatically.
- **Automated 15-Minute Auto-Unban Worker (`service.AutoUnbanService` & `scripts/system/autounban.sh`)**:
  - Automatically evaluates accounts in `suspended` status.
  - Automatically unbans and restores configurations across Xray (VLESS, VMESS, Trojan), Linux shadow/Dropbear (SSH), and NoobzVPN once the 15-minute cooldown elapsed.
  - Automatically resets quota counters for quota-suspended accounts.
  - Dispatches rich Telegram notification highlighting auto-recovery completion.
- **High-Concurrency Burst & Bulk Creation Engine**:
  - Zero-downtime batch provisioning supporting high concurrent order volumes from API without dropped requests or database locks.
  - Integrated WAL-mode SQLite pool coordination and atomic single-pass mutators.

## [5.6.2] - 2026-11-08

RDNS Integration Hardening, Active Detection & Diagnostics Engine, Collision-Free Interceptor Ports, and 1-Click Preset Setup: **Release 5.6.2**.

### Fixed
- **Port Conflict Resolution (`0.0.0.0:14053`)**:
  - Relocated RDNS local DNS interceptor from `5353` to `14053` to prevent fatal port collisions with autoscript's native telemetry sniffer (`dnsmasq` on `:5353`) and mDNS resolvers.
  - Automatically migrates legacy `0.0.0.0:5353` entries in `/etc/rdns/client.yaml` to `0.0.0.0:14053`.
- **Zero-Domain & Empty Ruleset Crash Fix (`rdns`)**:
  - Fixed fatal crash on startup when pairing a new exit node with 0 initial domains or an empty `{}` ruleset.
- **Log File & Strict Mount Hardening**:
  - Resolved `ProtectSystem=strict` write block by adding `ExecStartPre` to pre-create `/var/log/rdns-client.log` and granting `/var/log` in `ReadWritePaths`.
  - Added graceful fallback in `rdns-client` to stderr logging if the log file path is unwritable.

### Added
- **Seamless Backward Compatibility & Auto-Migration Engine (`update.sh`, `scripts/system/update.sh`)**:
  - Automatically checks existing `/usr/local/bin/rdns-client` version and upgrades to `v0.2.1` whenever update script runs, without touching user's rules or certificates.
  - Automatically migrates existing `/etc/rdns/client.yaml` from port 5353 to 14053 and restarts `rdns-client` seamlessly if it was active.
  - Guarantees 100% backward compatibility with existing exit nodes running `rdns-server` v0.2.0 or earlier.
- **Active Detection & Runtime Health Verification (`rdns-manager`, `menu-rdns`)**:
  - Replaced silent background subshells with synchronous start/restart, active detection polling (up to 6s), and real-time status diagnostics.
  - Interactive status checklist verifying daemon PID, DNS interceptor (:14053), SNI interceptor (:14300), QUIC interceptor (:14400), Netfilter TProxy rules, and log stream.
  - Comprehensive diagnostic dumping from `journalctl -u rdns-client` and `/var/log/rdns-client.log` on any startup issue.
- **Auto-Bootstrapping Engine**:
  - Automatically verifies and installs `/usr/local/bin/rdns-client`, `/etc/systemd/system/rdns-client.service`, `python3-pyyaml`, and log directories upon pairing or update.
- **Instant Preset Setup on Pairing**:
  - Interactive recommendation prompt immediately after pairing allowing 1-click loading of presets (`streaming`, `malaysia`, `indonesia`, `ai-services`, `ipcheck`).
- **New Maintenance Tools**:
  - `rdns-manager update` / `menu-rdns (13)`: On-demand RDNS client binary update and service synchronization tool.
  - `rdns-manager doctor` / `menu-rdns (12)`: System diagnostic audit tool.
  - `rdns-manager logs` / `menu-rdns (11)`: Real-time runtime log monitor.
  - `rdns-manager status`: Full health check and profile route breakdown.
  - Exit node reachability probe (Online / Offline status badge in node detail view).

## [5.6.1] - 2026-11-06

SmartDNS / RDNS Split Routing Native Integration, Media CDN Direct Bypass (>99% Bandwidth Savings), Safe Non-Destructive Update Engine, and Multi-Distro (EL9/EL10 & Alpine) Support: **Release 5.6.1**.

### Added
- **Native SmartDNS / RDNS Split Routing (`scripts/menu/menu-rdns.sh`, `scripts/rdns/rdns-manager.sh`, `scripts/rdns/presets/`)**:
  - Full native menu and CLI manager for domain-based split routing over mTLS Yamux stealth tunnels to exit nodes.
  - Multi-profile support with modular presets: `streaming` (popular OTT), `malaysia` (all `.my` TLDs, Astro, Sooka, banking), `indonesia` (all `.id` TLDs, BCA, Mandiri, BRI, pajak), `ipcheck`, `google`, `ai-services`, and `social-media`.
  - Longest-suffix rule evaluation engine with automated collision avoidance and domain simulation test (`rdns-manager test-domain`).
- **Media CDN Direct Bypass (`cdn_direct: true`)**:
  - Transparent direct connection for heavy streaming video delivery CDNs (`nflxvideo.net`, `aiv-cdn.net`, `googlevideo.com`, `hotstar-cdn.net`, `byteoversea.com`, etc.), reducing exit node bandwidth consumption by >99% while preserving geo-unblocking and catalog access.
- **Safe Non-Destructive Update Engine (`update.sh`, `scripts/system/update.sh`)**:
  - Upgrades all system scripts, shared libraries, API helpers, preset templates, and binaries while strictly guaranteeing existing user JSON configurations (`/etc/xray/config.json`, `/etc/rdns/rules.json`, `/etc/rdns/client.yaml`) and databases (`*.sqlite`) are never overwritten or altered.
- **Fail-Safe Lifecycle & Multi-OS Compatibility**:
  - Fixed nftables blackhole on service restart by binding listener ports prior to applying netfilter redirects.
  - Safe decoupled asynchronous service restart preventing HTTP/API request connection drops.
  - Added native OpenRC init script support alongside systemd units for Alpine Linux compatibility.

## [5.6.0] - 2026-11-02

Prebuilt Hardened Static Binaries (`Dropbear 2019.78`, `dnstt-server`, `autoscript-api`), Multi-Distro Enterprise Linux 9 & 10 Support, Zero-Downtime 100+ Simultaneous Order Burst Engine, Complete Auto-Detect User Login Endpoints, and Deep Security Hardening release: **Release 5.6.0**.

### Added
- **Prebuilt Hardened Static Binaries — Zero Compile Time on VPS (`scripts/build/build-dropbear-2019.sh`, `.github/workflows/release.yml`, `bin/`, `install.sh`, `menu-dropbear.sh`, `slowdns.sh`)**:
  - Automated multi-arch (`linux-amd64` & `linux-arm64`) static builds for **Dropbear `2019.78`** (`dropbear` + `dropbearkey`), **SlowDNS (`dnstt-server`)**, and **`autoscript-api`**, published both to GitHub Releases and synced into `bin/` with cryptographic SHA-256 verification before extraction and installation.
  - Linked static `Dropbear 2019.78` against `musl` + static `libxcrypt 4.4.36` (`--enable-hashes=all`) + `zlib`, providing native `/etc/shadow` password verification for both **EL10 `$y$` (`YESCRYPT`)** and **EL9 `$6$` (`SHA-512`)** without NSS shared-library dependencies or installing `Development Tools`/`gcc` on VPS nodes.
- **Multi-Distro Enterprise Linux 9 & 10 Support (`install.sh`, `scripts/lib/common.sh`, `fix-firewall.sh`, `optimize-rocky.sh`, `install-api.sh`)**:
  - Full compatibility across **Rocky Linux 9–10**, **RHEL 9–10**, **AlmaLinux 9–10**, and **Oracle Linux 9–10** (`x86_64` & `aarch64`), automatically enabling CRB / CodeReady Builder (including cloud RHUI & Oracle `ol9`/`ol10` repos) and EPEL 9/10 across both DNF4 and DNF5, resolving EL10 `iptables-nft` package changes, and locating `openvpn-plugin-auth-pam.so` dynamically.
- **Complete Auto-Detect User Login & Lifecycle Endpoints (`files/internal/service/monitor.go`, `service/account.go`, `handler/`, `router/router.go`)**:
  - Added `GET /api/users/{username}`, `GET /api/users/{username}/login`, and `GET /api/monitor/users/{username}` to auto-detect a user's protocol(s) (`ssh` [including `openssh`, `dropbear`, `ssh_ssl`, `ssh_ws`, `slowdns`, `openvpn`], `vless`, `vmess`, `trojan`, `noobz`) by username alone and return online status, active sub-protocols/transports, connected IPs, ISPs/ASNs, GeoIP locations, accessed apps/domains, quota summary (with 6-subprotocol `ssh_breakdown`), and connection `config` links.
  - Added `POST /api/accounts` & `POST /api/trials` (accepting `"protocol"` in JSON body), `POST /api/accounts/{protocol}/{username}/delete`, `DELETE /api/users/{username}`, `POST /api/users/{username}/delete`, and `POST /api/users/{username}/renew`.
- **Zero-Downtime 100+ Simultaneous Order Burst Engine (`files/internal/service/xray_config.go`, `service/shadow_lock.go`, `config/config.go`, `repository/account.go`)**:
  - Implemented **Leader-Follower Group-Commit Write Coalescing** in `XrayConfigManager` so 100+ simultaneous `POST /api/accounts/{protocol}` requests coalesce into 1 JSON parse + 1 atomic `.tmp` rename + 1 `xray -test` + 1 debounced (`250ms`) `systemctl reload-or-restart xray`.
  - Implemented `ShadowMutator` (`flock` on `/run/autoscript-shadow.lock` shared with `scripts/lib/account.sh`) batching concurrent SSH user creations into serialized `useradd` + a single batch `chpasswd` pipe so `/etc/passwd` never fails to lock.
  - Added per-connection SQLite DSN pragmas (`busy_timeout(15000)`, `journal_mode(WAL)`, `synchronous(NORMAL)`, `query_only(1)` on reader pool) and DB-first atomic reservation (`409 Conflict` on duplicate concurrent username races).
  - Verified with `Test100SimultaneousOrdersAndAutoDetectUserLogin` (200 simultaneous VLESS + SSH orders at a single barrier gate).

### Security
- **Compile-Time Hardened Dropbear `2019.78` (`scripts/build/build-dropbear-2019.sh`)**:
  - Enforces DNS-rebinding-proof binary sockaddr SSRF filtering (`netio.c` & `svr-tcpfwd.c`), blocking `direct-tcpip` forwarding to loopback (`127.0.0.0/8`, `0.0.0.0/8`, `::1`, `::`) on all internal control ports (`9000`, `10085`, `81`, `82`, `8081`, etc.) while permitting BadVPN UDPGW (`7100, 7200, 7300`), and blocking cloud metadata IMDS (`169.254.0.0/16`, `fc00::/7`, `fe80::/10`) and private RFC1918/CGNAT networks.
  - Enforces real-time `/etc/shadow` `sp_expire` account expiration inside `fill_passwd()` (`common-session.c`), disables remote port forwarding (`DROPBEAR_SVR_REMOTETCPFWD=0`), agent/X11 forwarding, DSA/3DES/CBC weak ciphers, and reverse-DNS lookup stalls.
- **OpenSSH, SELinux & Systemd Resilience Hardening**:
  - Added `/etc/ssh/sshd_config.d/00-autoscript.conf` (preceding cloud-init `50-*.conf` on EL9/EL10) with `PermitTTY no`, `AllowStreamLocalForwarding no`, `PermitTunnel no`, and `GatewayPorts no` for non-root tunnel accounts, plus SELinux `ssh_port_t` registration for port `3303`.
  - Enforced fail-closed SHA-256 verification in `install-api.sh`, `StartLimitIntervalSec=0` + `OOMScoreAdjust=-900` on `api-server.service`, and `proxy_next_upstream off` on Nginx `/api/`.

## [5.5.0] - 2026-11-02

Major Enterprise Performance, Multi-Layer Cryptographic Security, SSH All-Protocol Quota, Deep Live Session Telemetry, Flash-Sale Bulk Provisioning, and Extreme Rocky Linux 9 Optimization release: **Release 5.5.0**.

### Fixed
- **Firewalld & Rocky Linux 9 SELinux / Nginx `Permission denied` Remediation (`scripts/system/fix-firewall.sh` & `install.sh`)**:
  - Fixed `nginx: [emerg] bind() to 127.0.0.1:82 failed (13: Permission denied)` and upstream `502 Bad Gateway` errors on Rocky Linux 9 by registering internal proxy/API ports (`81, 82, 8080, 8443, 8888, 8585, 9000, 10011..10033`) into SELinux `http_port_t` and enabling `httpd_can_network_connect`, `httpd_can_network_relay`, `httpd_setrlimit`, and `haproxy_connect_any`.
  - Opened all missing public TCP/UDP VPN ports in `firewalld` (`22, 3303, 109, 143, 80, 8080, 8880, 2052, 2082, 2086, 2095, 443, 8443, 2053, 2083, 2087, 2096, 8888, 1194, 3128, 8000, 8585` TCP; `53, 5300, 443, 8443, 1194, 2200, 7100, 7200, 7300` UDP) while locking down internal ports (`81, 82, 8081, 9000, 10085`).
  - Added missing `location /api/` and `location /risqinf/` blocks to Nginx's `:82` HTTP/2 listener (`risqinf.conf`) so HTTPS clients negotiating ALPN `h2` via HAProxy `:443` reach the Go REST API cleanly.
- **Process-Isolated SSH Session Termination (`scripts/lib/account.sh`, `files/internal/service/account.go`, `install.sh`)**:
  - Configured `KillMode=process` on `dropbear.service` and replaced global `systemctl restart dropbear` calls during user deletion/suspension/expiry with targeted per-user PID termination so active tunnels of other SSH users are never dropped.
- **Xray Multi-Protocol Quota Counter Preservation (`scripts/lib/account.sh`)**:
  - Replaced destructive global `xray api statsquery -reset` with targeted per-user stat resets and single-transaction SQLite updates.
- **CI/CD Release Pipeline (`.github/workflows/audit.yml` & `.github/workflows/release.yml`)**:
  - Updated Go toolchain setup to `go-version-file: 'files/go.mod'` and included individual `.sha256` checksum assets in GitHub Releases so `install-api.sh` verifies prebuilt binaries end-to-end.

### Added
- **SSH All-Protocol Bandwidth Quota Engine (`scripts/ssh/quota-ssh.sh`, `loop-quota-ssh.service`, `ssh_proto_usage` table, `GET /api/quota/ssh`)**:
  - Real-time monotonic byte accounting and quota enforcement across **OpenSSH (`22, 3303`)**, **Dropbear (`109, 143`)**, **Direct SSH SSL/TLS (`443, 8443`)**, **SSH-WS (`80, 8080, 8888, 443`)**, **SlowDNS (`53, 5300`)**, and **OpenVPN (`1194`)**.
- **Deep Live Session Telemetry — Accessed Apps/Domains, Transport Protocol, ISP & GeoIP (`GET /api/monitor`, `cek-ssh`, `cek-vless`, `cek-vmess`, `cek-trojan`)**:
  - Real-time detection of **65+ applications and domains** accessed by connected users (*YouTube, Netflix, TikTok, Instagram, WhatsApp, Telegram, Discord, ChatGPT/OpenAI, Mobile Legends, PUBG, Shopee, Tokopedia*, etc.) via Xray tail-seek log analysis, outbound socket inspection, `nf_conntrack` Virtual IP correlation, and local DNS query telemetry (`dnsmasq-autoscript`).
  - Automatic **ISP / ASN** and **GeoIP City/Country** enrichment using 3-tier free APIs (`ip-api.com/batch` -> `ipwho.is` -> `freeipapi.com`) with 24-hour RAM and `/run/autoscript-geoip.cache` caching.
- **Flash-Sale Bulk Account Provisioning on Standard REST Endpoints (`POST /api/accounts/{protocol}`, `PUT /api/accounts/{protocol}`, `DELETE /api/accounts/{protocol}`, `POST /api/trials/{protocol}`, `scripts/system/add-bulk.sh`)**:
  - Unified single and bulk provisioning directly on standard REST endpoints so existing panels/bots remain 100% compatible while supporting up to **1,000 accounts in 1 single HTTP request** (via `count > 1`, `accounts` array, or top-level JSON array) with single-pass native Go Xray JSON mutation, single Xray reload, single SQLite WAL transaction, single `chpasswd` pipe, and `X-Idempotency-Key` retry deduplication.
  - Added `suspend`, `unsuspend`, `reset-quota`, `kick`, `system/cleanup`, `auth/verify`, `system/ports`, `system/optimize`, `system/services/{service}/{action}`, `system/audit-logs`, and full `vnstat` `/api/bandwidth`.
- **Million-Request Concurrency Architecture (`files/`)**:
  - Atomic in-memory SHA-256 token digest cache, 256-shard in-memory rate limiter, 256-shard anti-replay nonce store, `Singleflight` request coalescing + micro-TTL snapshots, async ring-buffered SQLite audit logger, separated SQLite WAL reader/writer pools, pure-Go `/proc` system readers, and Nginx `upstream api_backend { keepalive 256; }`.
- **5-Layer Strict SHA-256 + Canonical HMAC-SHA256 Security (`files/internal/security/verifier.go` & `menu-api.sh`)**:
  - Enforces Layer-0 IP/CIDR policy, Layer-1 constant-time `SHA-256(Bearer)` verification, Layer-2 `X-Content-SHA256` raw payload integrity, Layer-3 `X-Timestamp` anti-drift window, Layer-4 `X-Nonce` sharded anti-replay, Layer-5 `ASv5.5` Double-SHA256 canonical `HMAC-SHA256` signature, and mutual `X-Server-Signature` response headers.
- **Extreme Rocky Linux 9 Optimization (`scripts/system/optimize-rocky.sh`)**:
  - Hardware-tiered tuning (`1GB-EXTREME` through `8GB+-ENTERPRISE`) configuring ZRAM compressed swap, `kdump`/`crashkernel=no` reclamation, TCP BBR + `fq`, bounded socket memory on 1GB RAM VPS, `nf_conntrack` sizing, `journald` 16MB cap, and `GOMEMLIMIT` + `XRAY_RAY_BUFFER_SIZE=1` daemon caps.

### Security
- Eliminated all `--no-check-certificate` flags, unverified binary blobs (`dnstt` now compiled from official upstream Go source), open Squid proxy rules (`http_access allow localhost` only), Xray `127.0.0.0/8` SSRF gaps, UID `1000-65534` localhost internal port access, predictable `/tmp` cookie files, zip-slip archive extraction paths, and `jq` shell-interpolation vectors.

## [5.4.0] - 2026-09-13

Major feature release: **Release 5.4.0**. Introduces universal Reverse DNS (RDNS) mTLS Yamux stealth pairing client, interactive SkyNode-style TUI manager (`menu-rdns`), CLI engine (`rdns-manager`), collision-avoiding rule presets, main menu service monitoring, and installer/uninstaller cleanup (deprecated rclone removal).

### Added
- **RDNS Client Interactive TUI (`scripts/menu/menu-rdns.sh`)**:
  - Full SkyNode-styled interactive management interface with author credit to `github: @risqinf`.
  - Supports 1-click token pairing (`rdns://<base64>`), profile listing, profile deletion, preset rule loading/removing, custom domain rule addition/deletion, dry-run routing testing, and service reloading.
- **RDNS CLI Engine (`scripts/rdns/rdns-manager.sh`)**:
  - Robust pairing token decoder and certificate writer (`/etc/rdns/certs/`).
  - Automatic `client.yaml` profile injector and `rules.json` manager.
  - Suffix-based collision avoidance: automatically purges conflicting domain rules from other profiles when applying new rules to ensure deterministic longest-suffix routing.
  - Dry-run domain test matcher using longest-suffix matching algorithm.
  - Zero-downtime hot reloading via SIGHUP signal to `rdns-client`.
- **Instant Rule Presets (`scripts/rdns/presets/`)**:
  - `streaming.json`: Major streaming services (Netflix, Disney+ Hotstar, Viu, Vidio, Prime, HBO Max, Crunchyroll, etc.).
  - `malaysia.json`: TLD `.my` and Malaysian banking/fintech/telecoms (Maybank, CIMB, TNG, Boost, Astro, Unifi).
  - `indonesia.json`: TLDs `.id`, `.my.id`, `.co.id` and Indonesian banking/fintech/e-commerce (BCA, Mandiri, BRI, BNI, Dana, GoPay, Shopee, Pajak).
  - `ipcheck.json`: IP verification and speedtest providers (`ipinfo.io`, `api.ipify.org`, `speedtest.net`, `fast.com`, etc.).
  - `google.json`: Google core services and YouTube (`youtube.com`, `googlevideo.com`, `gmail.com`, `google.com`).
- **Main Menu Integration (`scripts/menu/menu.sh`)**:
  - Added real-time service status badge `RDNS Tunnel : [ ON ]` / `[ OFF ]`.
  - Added option `(•12) │ RDNS Client (mTLS Stealth Tunnel)` under `SERVER`.
- **Installer & Uninstaller Integration (`install.sh` & `uninstall.sh`)**:
  - Auto-installation of RDNS preset libraries into `/usr/local/sbin/rdns/presets/` and `/etc/rdns/presets/`.
  - Inclusion of `menu-rdns` and `rdns-manager` in `/usr/local/sbin/`.
  - Complete environment purging in `uninstall.sh`.

### Removed
- Removed deprecated legacy `rclone` binary installation and system service from `install.sh`.

## [5.3.0] - 2026-09-10

Comprehensive audit, authentic NoobzVPN core daemon alignment, and missing feature implementation release: **Release 5.3.0**. Resolves all incomplete integrations, brings `noobzvpns` CLI execution into 100% compliance with upstream specifications (`COMMANDLINE.MD`), introduces automated expiration for NoobzVPN (`xp-noobz`), implements SSH recovery API handler (`recovery-ssh`), enhances multi-protocol bulk generation and user checking, bolsters `/etc/api` backup/restore resilience, synchronizes SSL certificates across domains, and updates all documentation.

### Added
- **NoobzVPN Automated Expiration (`scripts/noobz/xp-noobz.sh`)**:
  - Built SQLite database-driven auto-expire daemon for NoobzVPN accounts.
  - Atomically purges expired accounts from the running daemon via authentic `noobzvpns remove "$user"`.
  - Updates account status in SQLite database to `expired`, writes audit logs, and sends Telegram alert notifications.
  - Integrated `xp-noobz` into `scripts/system/expire-all.sh` running periodically via `autoexpire.timer`.
- **SSH Account Recovery Shell API (`scripts/api/recovery-ssh.sh`)**:
  - Implemented missing shell API handler for SSH account recovery via standard input JSON stream.
  - Automatically re-provisions Linux OS user (`useradd -M -s /bin/false`), configures password (`chpasswd`), sets account expiration (`chage -E`), reloads Dropbear daemon, updates SQLite database status to `active`, and outputs standard JSON envelope.
- **Bulk Account Generator (`scripts/system/add-bulk.sh`)**:
  - Added option `5. NOOBZ` enabling bulk batch creation of NoobzVPN accounts.
  - Supports configurable quantity, duration, device limits, quota limits (GB), auto-generated passwords, and Telegram batch reporting.
- **Multi-Protocol User Checker (`scripts/system/cek-user.sh`)**:
  - Added NoobzVPN account inspection and formatting to `cek-user`.
- **API Server State Backup & Restore**:
  - Updated `scripts/system/backup.sh` to archive `/etc/api` (SQLite WAL checkpointed prior to backup).
  - Updated `scripts/system/restore.sh` to restore `/etc/api` with secure permissions (chmod 700 directory, chmod 600 files) and restart `api-server.service`.
- **SSL Certificate Synchronization**:
  - Synchronized domain renewal and certificate updates in `scripts/system/change-domain.sh` and `scripts/menu/menu-host.sh` to automatically copy renewed Xray certificates to `/etc/noobzvpns/{cert.pem,key.pem}` and restart `noobzvpns`.

### Changed
- **Authentic NoobzVPN CLI Alignment (`scripts/lib/account.sh` & Go REST API)**:
  - Replaced legacy/erroneous subcommands (`noobzvpns user add/remove/edit`) with authentic syntax verified from `COMMANDLINE.MD`:
    - Create: `noobzvpns add <user> -p <pass> -e <days> [-b <quota_gb>] [-d <limit_dev>]`
    - Delete: `noobzvpns remove <user>`
    - Renew: `noobzvpns edit <user> -e <days>` (with fallback to `noobzvpns renew <user>`)
    - Suspend / Block: `noobzvpns block <user>`
    - Recovery / Unblock: `noobzvpns unblock <user>` / re-add
  - Updated `files/internal/service/account.go` REST API service handlers (`createNoobzAccount`, `DeleteAccount`, `RenewAccount`, `RecoverAccount`, `UpdateAccount`) to execute authentic CLI commands.
  - Standardized client configuration output string (`${domain}:8585@${user}:${pass}`) and ports (`Port TCP: 8585`, `Port HTTP: 80, 8080`, `Port TLS: 443`).
- **Database Migration (`scripts/system/db-migrate.sh`)**:
  - Added `migrate_proto noobz` to database verification and repair routine.
- **Installer & Uninstaller**:
  - Added `/etc/xray/recovery/noobz` directory provisioning and `8585/tcp` firewalld rule to `install.sh`.
  - Added cleanup of `recovery-noobz`, `xp-noobz`, `limit-speed`, and `bw-monitor` to `uninstall.sh`.
- **Documentation**:
  - Updated `README.md`, `VERSION`, `install.sh`, and `docs/API.md` to version 5.3.0.
  - Documented full 25-script 5x5 Shell API matrix in `docs/API.md`.

## [5.2.0] - 2026-09-10

Maintenance and database integrity release: **Release 5.2.0**. Resolves SQLite database CHECK constraint collision on `protocol` column for NoobzVPN accounts, implements automatic zero-downtime database migration for existing installations, and packages the complete multi-module repository.

### Fixed
- **Database (`scripts/lib/db.sh`)**:
  - Fixed `CHECK constraint failed: protocol IN ('ssh','vless','vmess','trojan') (19)` when creating NoobzVPN accounts (`add-noobz`, `trial-noobz`, and API handlers).
  - Added `'noobz'` to the allowed protocol CHECK constraint (`protocol IN ('ssh','vless','vmess','trojan','noobz')`).
  - Added automated schema migration in `db_init()` that safely upgrades existing `/etc/xray/xray.db` tables without data loss or downtime.
  - Eliminated `date: invalid date '@'` error and missing `Expired` field during NoobzVPN account generation.

## [5.1.0] - 2026-09-10

Maintenance and stability release: **Release 5.1.0**. Fixes NoobzVPN core daemon schema parsing and service execution, auto-provisions required TLS certificate artifacts, enriches the SlowDNS terminal UI with interactive cues, and fixes API parameter alignment.

### Fixed
- **NoobzVPN (`noobzvpns`) Configuration Schema**:
  - Resolved fatal `ConfigTomlError: missing field tls_version` caused by empty `[tcp_ssl]` block in `/etc/noobzvpns/config.toml`.
  - Added required Serde deserialization fields (`tls_version = "AUTO"`, `key_pem`, `cert_pem`) while keeping `#local_host = ["443"]` disabled for HTTP upstream proxying.
  - Automated generation and validation of SSL certificate (`/etc/noobzvpns/cert.pem`) and private key (`/etc/noobzvpns/key.pem`) during installation.
  - Initialized default `/etc/noobzvpns/db_user.json` database structure.
  - Added `WorkingDirectory=/etc/noobzvpns` and standard `Description=NoobzVpn-Server` to `noobzvpns.service` systemd unit to guarantee Unix socket (`db.socket`) and database paths resolve properly.
- **API Account Handler**:
  - Corrected parameter signature call in `scripts/api/add-noobz.sh` to properly align `limit_ip` (device limit) and `days` with `acc_noobz_create`.

### Enhanced
- **SlowDNS (DNSTT) Terminal UI**:
  - Added dynamic, colored interactive input prompts (`Input Nameserver : `, `Input New Nameserver : `, `Input confirmation : `).
  - Added formatted `"Select menu [0-6] : "` prompt in `menu-slowdns.sh`.
  - Added `"Press Enter to continue..."` blocking pauses after all actions (Start, Stop, Change NS, Regen Key, Install, Uninstall) to prevent screen flashing and improve user navigation flow.

## [5.0.0] - 2026-09-10

Major milestone: **Release 5.0.0**. Full enterprise launch with native NoobzVPN core daemon integration, SlowDNS (DNSTT) stealth tunneling, full multi-transport Xray matrix (WebSocket, HTTPUpgrade, XHTTP, gRPC), unified Go RESTful API daemon, authentic hardware device tracking, comprehensive API documentation, and enhanced backup/restore system.

### Added
- **NoobzVPN (`noobzvpns`) Protocol & Architecture**:
  - Full automated installation and uninstallation of `noobzvpns` binary from upstream GitHub repository.
  - HTTP-only daemon listener on `127.0.0.1:8585` configured with `identifier = "risqinf"`, proxied through Nginx via `upstream noobz_ws` on path `/noobz` (ports 80 and 443 with WebSocket upgrades).
  - Authentic realtime device-id tracking and data integrity: reads authentic device hashes (`statistic.active_devices`) and byte traffic directly from `/etc/noobzvpns/db_user.json`.
  - Complete CLI suite: `add-noobz`, `trial-noobz`, `delete-noobz`, `renew-noobz`, `list-noobz`, `config-noobz`, `cek-noobz`, and `recovery-noobz`.
  - Interactive management submenu (`menu-noobz`) with live status badge and service control.
  - Main menu dashboard integration with NoobzVPN account counter and service badge.
  - Encrypted backup and restore support for `/etc/noobzvpns` configurations and user database.
  - Full Go RESTful API daemon and shell API handlers (`/api/v1/accounts/noobz`, `/api/v1/trials/noobz`, `/api/v1/config/noobz`, `/api/v1/monitor/noobz`).
- **Exhaustive Documentation & API Reference**:
  - Completely rewritten `docs/API.md` documenting all endpoints, request/response models, rate limiting, and status codes.
  - Comprehensive `README.md` with system architecture diagrams, port matrices, routing maps, and management overview.
- **SlowDNS (DNSTT) Tunnel Server**:
  - High-performance, lightweight DNS Tunneling daemon via `dnstt-server` (<15MB RAM).
  - Port binding on `:5300/udp` with non-conflicting firewall redirection (`53/udp -> 5300/udp`) to protect local resolvers.
  - Direct proxying to Dropbear SSH (`127.0.0.1:109`).
  - Interactive management panel (`menu-slowdns`) and CLI command (`slowdns`) supporting install, uninstall, service control, nameserver alteration, and keypair regeneration.
  - Conditional SlowDNS status badge on the main menu dashboard and SSH panel.
  - Automated inclusion of Nameserver and Public Key in SSH account creation outputs (CLI and Telegram HTML).
  - Full integration into encrypted backup (`backup.sh`), recovery (`restore.sh`), and uninstaller (`uninstall.sh`).
- **Full Xray Transport Matrix (XHTTP, HTTPUpgrade, gRPC, WebSocket)**:
  - Added XHTTP (`/vless-xhttp`, `/vmess-xhttp`, `/trojan-xhttp`) configuration and upstreams across HAProxy and Nginx.
  - Added HTTPUpgrade (`/vless-hu`, `/vmess-hu`, `/trojan-hu`) configuration.
  - Added gRPC routing (`vless-grpc`, `vmess-grpc`, `trojan-grpc`).
  - Updated Nginx configurations to modern `http2` directive and WebSocket upgrade maps.
- **Go RESTful API Daemon (`api-server`) Enhancements**:
  - Native Go daemon using FastHTTP and zero-CGO SQLite driver.
  - Added SlowDNS monitoring and status endpoint: `GET /api/system/slowdns`.
  - Added SlowDNS and NoobzVPN to `GET /api/system/services`.
  - Enriched SSH account generation (`add-ssh.sh`, `trial-ssh.sh`) with SlowDNS config objects.
  - Updated Go model and handlers to return all available protocol transports.
- **SSH Bandwidth Quota System**:
  - Unified quota management across SQLite database and live connection monitors.

### Changed
- Promoted project release status to production **Release 5.0.0**.
- Streamlined installer (`install.sh`) and uninstaller (`uninstall.sh`) to version 5.0.0 baseline.

## [4.0.0] - 2026-09-10

SlowDNS (DNSTT) integration, Go API parity, and multi-transport expansion: **Release 4.0.0**.

### Added
- **SlowDNS (DNSTT) server stack (`scripts/system/slowdns.sh`, `scripts/menu/menu-slowdns.sh`)**:
  - `dnstt-server` on `:5300/udp` forwarding to Dropbear (`127.0.0.1:109`), with `53/udp -> 5300/udp` firewall redirect, keypair generation, nameserver management, and CLI/menu lifecycle (install, uninstall, start, stop, restart, change-ns, regen-key, info).
  - SlowDNS nameserver + public key appended to SSH account creation output (CLI and Telegram) via `scripts/lib/account.sh`, plus SlowDNS status in `menu-ssh`, `menu` and main dashboard.
  - SlowDNS included in backup/restore archives.
- **Go REST API endpoints**:
  - `GET /api/system/slowdns` (service state, nameserver, public key, port, target).
  - SlowDNS entry in `GET /api/system/services`.
  - SSH account response enriched with SlowDNS config fields; `ConfigLink` returns the full transport map and port matrix.
- **Multi-transport Xray matrix**:
  - HTTPUpgrade (`/vless-hu`, `/vmess-hu`, `/trojan-hu`), XHTTP (`/vless-xhttp`, `/vmess-xhttp`, `/trojan-xhttp`) and gRPC (`vless-grpc`, `vmess-grpc`, `trojan-grpc`) added to Xray inbound config, nginx/haproxy routing (including HTTP/2 on port 82) and all account links (CLI + Telegram + API).
  - SSH quota and monitor parity in the API; IP ASN/Geo lookup; formatted Xray sniffing JSON.

### Fixed
- Nginx HTTP/2 listener (`:82`) now proxies XHTTP routes with request buffering disabled.
- Backup: local archive is removed when delivered remotely; only the latest is kept locally.

## [0.3.0] - 2026-08-30

Go API scaffolding, Squid proxy and release automation: **Release 0.3.0**.

### Added
- **Go API server integration (`files/`)**:
  - Native Go API daemon wired behind Nginx, replacing the legacy versioned API surface.
  - Live SSH-WS traffic integration in the account API and 1:1 live Xray stats for VLESS/VMESS/Trojan in the check-usage API.
  - `install-api.sh` / `uninstall-api.sh` plus redesigned `menu-api` with SQLite-backed API tokens.
- **Squid Proxy** (`:3128`) with service management, installer, and uninstaller support.
- **CI/CD**: release workflow, audit workflow, contributors showcase automation, auto-release on tag push, binary auto-download in the installer.
- `change-banner` menu/command.

### Fixed
- Duplicate account checks, `cek-ssh` session detection upgrade, and API 500 error fixes.

## [0.3.0-beta] - 2026-08-01

Direct upgrade to **v0.3.0-beta**. Consolidates Cloud Vault integration, multi-method Backup & Restore, bandwidth monitoring, speed limiting, Go API server integration, systemd timer migration, OpenVPN TCP consolidation, SELinux policies, and scanner protection fixes.

### Added
- **Cloud Vault Integration (`cloud-vault`)**: Integrated backup API server ([sela-putri/cloud-vault](https://github.com/sela-putri/cloud-vault)) supporting remote encrypted backup storage and code-based restore functionality (`url=""` variable configuration support).
- **Multi-Method Backup & Restore Menu**: Restructured `menu-backup` with 3 distinct backup & restore methods:
  1. **Telegram Bot** (send encrypted backup archive to Telegram / restore via Telegram File ID)
  2. **Manual File Zip** (save or restore local `.zip` archives)
  3. **Cloud Vault** (upload or restore via Cloud Vault API and 1-click restore codes)
- **Selectable Auto-Backup Type**: User can configure which backup method (Manual Zip, Telegram Bot, or Cloud Vault) is executed automatically by the scheduled systemd backup timer (`/etc/xray/autobackup.type`).
- **Cloud Vault Configuration**: Dedicated menu option and helper functions to configure and update the Cloud Vault API URL (`/etc/xray/cloudvault.url`).
- **Bandwidth Monitor & Speed Limiter**:
  - Added `bw-monitor` (`bw-monitor.sh`) for live bandwidth monitoring per interface and user.
  - Added `limit-speed` (`limit-speed.sh`) for dynamic interface and client speed shaping via `tc` / `wondershaper` qdisc rules.
- **Go API Server (`apiserver`)**: Added native Go REST API server implementation in `files/internal/` and `files/cmd/apiserver` for high-performance SQLite-backed VPN account management.
- **Systemd Timers Migration**: Replaced all legacy cron jobs with native systemd timers (`autoexpire.timer`, `limit-ip-ssh.timer`, `backup.timer`, `fixlog.timer`) and added `expire-all` script.
- **SELinux Compatibility**: Automated SELinux boolean configuration (`httpd_can_network_connect=1`) in `install.sh` to prevent Nginx proxying 13 Permission Denied errors on EL9 Enforcing systems.
- **ISP Scanner Shield (`FIX-GUIDE.md`)**: Nginx status code 444 guards (`return 444` when `Upgrade: websocket` header is absent) to silently drop ISP scanner probes.
- **Contributors Section**: Added a contributors showcase in `README.md` acknowledging contributions by `sela-putri` and `risqinf`.

### Changed
- **OpenVPN Architecture**: Removed OpenVPN UDP (port 2200/udp) to simplify firewall rules and focus on OpenVPN TCP (port 1194/tcp) for maximum stability and gaming compatibility (PUBG Mobile, MLBB, etc.).
- **SSH WebSocket Dual Payload Fix**: Improved Nginx root-path `/` request discrimination using `Sec-WebSocket-Key` header checking to prevent VMESS clients and raw SSH WebSocket injectors from conflicting.
- **Traffic Accounting & Monitors**:
  - Xray traffic accounting now tracks both uplink and downlink for all account tiers (including unlimited accounts).
  - Account checkers (`cek-ssh`, `cek-vless`, `cek-vmess`, `cek-trojan`) updated to list active connections only, with ANSI-tolerant log parsing and liveness correlation.
- **Telegram Delivery Improvements**: Added HTML escaping for dynamic account link fields, rate-limit (HTTP 429) retry handling with backoff, and plain-text fallback delivery.
- **System Menu & Service Management**: Enhanced `status` command with interactive service controls (start/stop/restart/enable/disable) for installed services.

### Refactored & Fixed
- Refactored `backup` and `restore` system commands (`scripts/system/backup.sh` and `scripts/system/restore.sh`) to support multi-target CLI options and automatic fallback handling.
- Enhanced shared library `scripts/lib/common.sh` with paths and helpers for Cloud Vault URL (`get_cloud_vault_url`) and Auto-Backup Type (`get_autobackup_type`).
- Updated `install.sh` to initialize default backup configurations (`autobackup.type` and `cloudvault.url`).

## [0.2.0-beta] - 2026-06-10

Developed for **Rocky Linux 9**. Builds on 0.1.0-beta with routing, output,
logging, and resource-tuning improvements from live VPS testing.

### Added
- SSH-SSL/TLS (SNI) direct tunneling on port 443 alongside SSH-WebSocket.
  HAProxy now terminates TLS on 443 and splits the decrypted stream: an HTTP
  request line goes to the WebSocket stack (nginx -> Xray/ssh-ws), and any
  other (raw SSH) stream is sent straight to Dropbear. One 443 port now serves
  SSH-WS, SSH-SSL/SNI, VMESS, VLESS, and Trojan together. Account output lists
  the SSH SSL port (443).
- Telegram setup menu (`set-telegram`, under System): configure the bot token
  and admin chat id from the panel, send a test message, or clear the config.
  Previously these had to be created by hand at `/etc/xray/{bot.key,client.id}`.
- Service-status overview (`status`, under System): lists every installed
  component (HAProxy, Nginx, Xray, Dropbear, ssh-ws, OpenSSH, OpenVPN, vnStat,
  rsyslog, cron, firewalld, quota/ip-limit loops) with colored ON/OFF and ports.
- 3-state SSH tunnel badge on the main menu and status page: green when both
  Dropbear and ssh-ws are up, yellow when only one is up, red when both down.
- Grouped main menu (Account Panels / Tools / Server) plus a new `menu-system`
  submenu (domain+SSL, DNS, stream check, speedtest, Xray/Dropbear version,
  timezone, service status, Telegram setup, uninstall); `change-dns` extracted
  as a standalone command.

### Changed
- RAM/CPU auto-tuning: Nginx connections, HAProxy `maxconn`, TCP buffers,
  `fs.file-max`, swap size, and `vm.swappiness` scale to the machine so it fits
  a 1 CPU / 1 GB VPS and scales up on larger ones.
- VMESS now uses true multipath: the Xray vmess inbound listens on path `/`,
  Nginx routes by path/handshake, and all VMESS links advertise path `/`.
- Rewrote `xray.service` (uses `xray run -config`, `ExecReload`, higher
  resource limits, `Nice=-10`); removes any unit created by the XTLS installer.
- `rsyslog` is installed and `authpriv` routed to `/var/log/secure`; Dropbear
  logs via syslog (dropped `-E`) so logins are visible there.
- SSH IP-limit counts only currently-live sessions (via `ss` + proxy-port).
- `fixlog` keeps the tail of `ssh-ws.log` and `/var/log/secure` instead of
  wiping them, so the live SSH monitor keeps its proxy-port -> IP/user mapping.
- Both `install.sh` and `uninstall.sh` self-delete when they finish.

### Fixed
- **SSH-WS "400 Bad Request"** (Xray logged `unsupported version: 13 not found
  in 'Sec-Websocket-Version'`). SSH-WS payloads use path `/` like VMESS
  multipath but are not real WebSocket handshakes, so they hit the VMESS
  inbound and were rejected. Nginx now discriminates at `/` by the
  `Sec-WebSocket-Key` header (present only on genuine WS clients): with it →
  VMESS, without it → ssh-ws. An explicit `/ssh` path is also provided (the
  recommended payload), with the correct `Connection: upgrade` mapping and long
  proxy timeouts so tunnels stay open.
- **Login monitor client IP.** Xray's access line is
  `... from <IP>:port accepted ...`; the parser read the wrong field and
  printed a literal "from". It now reads the token after `from` and counts
  distinct client IPs within a recent window, so one client that reconnects
  many times shows as a single IP with its real address.
- **Uninstall is now complete.** Removes the SSH system users it created
  (`userdel --force`, killing their sessions first, from the DB list so only
  script-created accounts are touched), HAProxy config + combined PEM, and
  acme.sh data; restores a working `nginx.conf` (ours `include`s the removed
  `risqinf.conf`); removes `/etc/xray`, `/etc/openvpn`, and the web/log dirs;
  and closes the firewall ports/masquerade it opened (keeps port 22).
- **OpenVPN certificates** are generated non-interactively (EasyRSA batch mode
  with pre-filled fields) and every credential (CA, server cert/key, DH, TA) is
  verified non-empty before the client `.ovpn` profiles are considered valid.
- OpenVPN download links 404: Nginx `/risqinf/` alias now points to
  `/var/www/html/risqinf/` (where the `.ovpn` files are written).
- SSH login "incorrect username or password": register `/usr/sbin/nologin`
  in `/etc/shells` (PAM `pam_shells`).
- vnStat daemon is enabled/started at install so the bandwidth panel works
  (fixes "Failed to open database /var/lib/vnstat/vnstat.db").
- Rewrote `menu-backup` (was a broken inline `menu()`/`backup`/`restore` that
  shadowed the global menu) to call the real `backup`/`restore` commands.

### UI
- Modern, uniform UI: heavy-framed centered headers (`• TITLE •` between
  `━` edges), a light `─` rule for in-panel separators, bracketed status
  badges (`[ ON ]` / `[ WARN ]` / `[ OFF ]`), section labels with a `»` marker,
  and `│`-separated numbered options via `ui_opt`. Shared `ui_kv`/`ui_status`
  rows give every "label : value" a colored colon.
- Main menu shows each service on its own aligned `[ ON ]/[ OFF ]` row
  (SSH+WS, Xray, Nginx, HAProxy, OpenVPN); status page reuses the same badges.
  All width-adaptive so it stays tidy on small phone terminals (Termux/PuTTY).
- All decorative glyphs in terminal output replaced with ASCII so they render
  on every terminal/codepage. Telegram messages keep their rich HTML formatting
  for copy-paste by sellers.
- Login checker (cek-vless/vmess/trojan) shows per-account IP usage vs limit,
  quota used vs limit, expiry, and active IPs.
- Shared SSH display helpers so create/trial/view/checker all show the full
  detail block (ports, HTTP-custom config, WS payload, OpenVPN links).
- Defined the previously-undefined main-menu colors (`PURPLE`/`LIGHT`).
- Removed the duplicate "Change Domain" main-menu entry (it lives under
  System → Change Domain / Renew SSL).

## [0.1.0-beta] - 2026-06-10

First public beta. Developed for **Rocky Linux 9**.

> Beta notice: this release is for testing. The RESTful API server is not yet
> shipped (handlers exist; the HTTP server will be built in a later release).

### Added
- Apache License 2.0 and `.gitignore`.
- Organized project layout: `scripts/{lib,menu,ssh,vless,vmess,trojan,system,api}`,
  `docs/`, `files/`.
- SQLite database (`/etc/xray/xray.db`) as the single source of truth, with
  `accounts`, `audit_log`, and `meta` tables (WAL, foreign keys, CHECK
  constraints, soft-delete, audit logging).
- Shared libraries: `common.sh`, `db.sh`, `xraycfg.sh`, `account.sh`.
- Pure-JSON Xray `config.json` managed with `jq`; every change is validated
  with `xray -test` and rolled back on failure.
- `db-migrate` to import legacy `.txt` accounts and strip config markers.
- Strict firewall allowlist; internal services bound to `127.0.0.1`.
- Service health checks during install; certificate issuance verified before
  starting services.
- Rich, copy-paste-friendly account output (terminal + Telegram HTML) for
  SSH/VLESS/VMESS/Trojan create, trial, and view.
- SSH-over-WebSocket via GO-TUNNEL PRO (risqinf/websocket-proxy) static Go
  binary, tuned for Rocky Linux 9 (`--auth-log /var/log/secure`, runs as root);
  also provides UDPGW on `7300`.
- Live SSH session monitor (`cek-ssh`): correlates ssh-ws.log bandwidth and
  the real client IP to each username via the proxy-port ↔ /var/log/secure
  mapping (informational; no SSH quota enforcement).
- `rsyslog` setup so `authpriv` (SSH/Dropbear logins) is written to
  `/var/log/secure` on minimal EL9 installs.
- RAM/CPU auto-tuning: the installer detects total RAM and CPU and scales
  Nginx `worker_connections`/`worker_rlimit_nofile`, HAProxy `maxconn`, TCP
  buffer sizes, `fs.file-max`, swap size, and `vm.swappiness` accordingly —
  fits a 1 CPU / 1 GB VPS and scales up on larger machines.
- Clean, tabular `docs/API.md` describing the JSON handler contract.

### Changed
- Installer fetches the repository tarball from GitHub and deploys command
  scripts to `/usr/local/sbin` as bare names (no `.sh`); libraries to
  `/usr/local/sbin/lib`; API handlers to `/usr/local/sbin/api`.
- IP-limit enforcement uses a consecutive-violation grace threshold and
  suspends (recoverable) instead of hard-deleting. SSH IP-limit counts only
  currently-live sessions (via `ss` + proxy-port correlation).
- Dropbear logs via syslog (dropped `-E`) so logins reach `/var/log/secure`.
- Backup/restore now archive the SQLite database and pure-JSON config.

### Fixed
- SSH login failures ("incorrect username or password"): register the nologin
  shell (`/usr/sbin/nologin`) in `/etc/shells` so PAM's `pam_shells` accepts
  tunneling accounts.
- Replaced the fixed Nginx `worker_connections 1048576` (which reserved
  ~445 MB per worker and could OOM a 1 GB VPS) with RAM-aware values.
- Removed a stray `stress-ng --vm-bytes 1G` swap "test" that could OOM a
  low-RAM box during install.

### Security
- Removed a leaked Google Drive OAuth token; rclone is configured
  interactively.
- Strict input validation (username, password, duration, days, domain,
  prefix) across menu and API entry points to prevent path traversal and
  argument injection.
- Backup encryption password is requested at install and stored at
  `/etc/xray/backup.pass` (chmod 600); private keys are chmod 600;
  `/etc/xray` is chmod 700.
- Removed personal names; normalized repository URLs to
  `github.com/risqinf/autoscript`.

### Removed
- Legacy `.txt` account files and `config.json` comment markers.
- Ads Block (helium) menu entry.

[5.7.0]: https://github.com/risqinf/autoscript/releases/tag/v5.7.0
[5.6.4]: https://github.com/risqinf/autoscript/releases/tag/v5.6.4
[5.6.3]: https://github.com/risqinf/autoscript/releases/tag/v5.6.3
[5.6.2]: https://github.com/risqinf/autoscript/releases/tag/v5.6.2
[5.6.1]: https://github.com/risqinf/autoscript/releases/tag/v5.6.1
[5.6.0]: https://github.com/risqinf/autoscript/releases/tag/v5.6.0
[5.5.0]: https://github.com/risqinf/autoscript/releases/tag/v5.5.0
[5.4.0]: https://github.com/risqinf/autoscript/releases/tag/v5.4.0
[5.3.0]: https://github.com/risqinf/autoscript/releases/tag/v5.3.0
[5.2.0]: https://github.com/risqinf/autoscript/releases/tag/v5.2.0
[5.1.0]: https://github.com/risqinf/autoscript/releases/tag/v5.1.0
[5.0.0]: https://github.com/risqinf/autoscript/releases/tag/v5.0.0
[4.0.0]: https://github.com/risqinf/autoscript/releases/tag/v4.0.0
[0.3.0]: https://github.com/risqinf/autoscript/releases/tag/v0.3.0
[0.3.0-beta]: https://github.com/risqinf/autoscript/releases/tag/v0.3.0-beta
[0.2.0-beta]: https://github.com/risqinf/autoscript/releases/tag/v0.2.0-beta
[0.1.0-beta]: https://github.com/risqinf/autoscript/releases/tag/v0.1.0-beta
