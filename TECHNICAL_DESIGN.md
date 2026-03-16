# Remote Rofi Launcher — Technical Design Document

**Project:** SVA / Remote Rofi Launcher
**Components:** `rofi-bridge` (PC daemon) · `rofi-app` (Android)
**Scope:** LAN-only, personal use, no cloud dependency
**Last updated:** 2026-03-16

---

## Table of Contents

1. [Overview](#1-overview)
2. [System Architecture](#2-system-architecture)
3. [Network Model](#3-network-model)
4. [Security Model](#4-security-model)
5. [PC Daemon — rofi-bridge](#5-pc-daemon--rofi-bridge)
6. [Android Application — rofi-app](#6-android-application--rofi-app)
7. [API Reference](#7-api-reference)
8. [Configuration Reference](#8-configuration-reference)
9. [Technology Choices & Trade-offs](#9-technology-choices--trade-offs)
10. [Deployment](#10-deployment)

---

## 1. Overview

Remote Rofi Launcher lets an Android phone control a Linux PC over a local network. The phone displays the same nested menu defined in the rofi-menu `config.json` file, and executing an entry triggers the corresponding command on the PC — opening a terminal, launching an application, running a build script, or issuing a system command.

The project has two components:

- **rofi-bridge**: a small HTTP daemon running on the PC. It serves the menu configuration and executes commands on demand.
- **rofi-app**: a Flutter application for Android. It discovers the daemon on the LAN, parses the menu, and communicates over HTTP.

### Goals

- No cloud infrastructure, no third-party relay services, no accounts.
- Works on any network the PC and phone share — home, office, university.
- Commands are defined once in the existing `config.json`; no duplicate configuration.
- The attack surface is small and well-defined, even though the tool is personal.

### Non-goals

- Cross-network access (the phone on mobile data reaching a PC on a different network) is explicitly out of scope. The design can be extended with a VPN layer (Tailscale, ZeroTier, WireGuard) on top, but this document does not cover that.
- Multi-user or multi-PC setups are not supported.

---

## 2. System Architecture

```
┌──────────────────────────────────────┐
│            Android Phone             │
│                                      │
│  ┌────────────────────────────────┐  │
│  │          rofi-app              │  │
│  │                                │  │
│  │  DiscoveryService (NsdManager) │  │
│  │  PcService        (HTTP)       │  │
│  │  MenuScreen       (Flutter UI) │  │
│  └────────────┬───────────────────┘  │
│               │ HTTP + Bearer token  │
└───────────────┼──────────────────────┘
                │  LAN (same router)
┌───────────────┼──────────────────────┐
│               │                      │
│  ┌────────────┴───────────────────┐  │
│  │         rofi-bridge            │  │
│  │                                │  │
│  │  HTTP server  (Python)         │  │
│  │  mDNS service (zeroconf)       │  │
│  │  Command exec (subprocess)     │  │
│  └────────────────────────────────┘  │
│                                      │
│           Linux PC (Arch)            │
│   ~/.config/rofi-menu/config.json    │
└──────────────────────────────────────┘
```

Communication is plain HTTP over the LAN. The daemon exposes two endpoints:

- `GET /config` — returns the raw `config.json` for the app to parse and render.
- `POST /run` — receives a menu path and executes the corresponding command.

All requests require a `Bearer` token in the `Authorization` header.

---

## 3. Network Model

### LAN scope

Both devices must be connected to the same router — the PC via Ethernet or WiFi, the phone via WiFi. In this setup they share a private IP subnet (typically `192.168.x.x` or `10.0.0.x`). Direct TCP connections between them are possible without any port forwarding or external infrastructure.

### The IP problem

Neither the PC nor the phone has a stable IP address on a network they do not control. DHCP leases are dynamic by design, and since the PC is carried between networks (home, office), its LAN IP changes constantly.

Hardcoding an IP address in the app would require reconfiguring it every time the network changes. This is not acceptable.

### mDNS discovery

The daemon registers a Multicast DNS (mDNS) service record of type `_rofi-bridge._tcp` via the `zeroconf` Python library. mDNS broadcasts this record on the LAN without requiring a DNS server. Any device on the same subnet can query for `_rofi-bridge._tcp` and receive the current IP and port of the daemon.

On the Android side, service discovery uses the `nsd` package (version 4.x), which wraps Android's native `NsdManager` API. When the app starts, it issues an mDNS query and waits up to 8 seconds for a response. If the daemon responds, the app saves the discovered IP locally (in Android Keystore-backed secure storage) and proceeds.

### Manual IP fallback

If mDNS fails — for example on networks with AP isolation or multicast filtering active — the app falls back to the last successfully saved IP. If no IP has ever been saved, the user can enter one manually in the Settings screen.

### AP isolation

Many home and office routers ship with **AP isolation** (also called "client isolation" or "wireless isolation") enabled. This feature prevents direct traffic between Wi-Fi clients, which includes multicast packets used by mDNS. When AP isolation is active, the daemon's mDNS announcement will not reach the phone even though TCP connections between the two devices work normally (TCP traffic is routed through the access point, while multicast is filtered before it reaches other clients).

If mDNS discovery consistently fails on a particular network, disabling AP isolation in the router's wireless settings resolves the issue. As a permanent workaround, entering the PC's IP manually in the app's Settings screen is reliable and requires no router access.

### Daemon IP binding and network changes

The daemon binds the HTTP server and registers the mDNS service on the LAN IP detected at startup. If the PC moves to a different network (or the DHCP lease changes), the daemon must be restarted so it picks up the new address:

```bash
systemctl --user restart rofi-bridge
```

The service is managed by systemd and restarts automatically on failure, but it does not detect IP changes at runtime. This is a known limitation for a daemon that binds to a specific interface address.

---

## 4. Security Model

### Threat model

The daemon runs on a private LAN and is not exposed to the internet. The realistic threats are:

- A device on the same network (IoT device, guest Wi-Fi client, another user on the office network) discovers the daemon and sends requests.
- The phone is lost or compromised; an attacker uses it to issue commands.
- Traffic on the LAN is intercepted (passive sniffing).

The design does not protect against an active attacker with persistent access to the PC itself. Physical and OS-level security are out of scope.

### Layer 1 — Bearer token authentication

Every HTTP request must include an `Authorization: Bearer <token>` header. The token is a 32-byte random value encoded as base64, generated at setup time by `openssl rand -base64 32`. Without the correct token the daemon returns `401 Unauthorized` and logs the source IP.

The token is stored on the Android side in `FlutterSecureStorage` with `encryptedSharedPreferences: true`, which uses Android's Keystore system. The token is never stored in plaintext on the device.

On the PC side the token lives in `~/.config/rofi-bridge/config.toml`, which is owned by the user and not world-readable.

### Layer 2 — Command whitelist via path traversal

The app never sends a shell command string to the daemon. It sends a JSON path — a list of label strings representing the navigation from the root menu to the selected entry:

```json
{ "path": ["💻 Development", "Neovim"] }
```

The daemon traverses its own local copy of `config.json` following that path. If the path resolves to a leaf node with a `::cmd` key (or a plain string), the command is executed. Otherwise the request is rejected with `400`.

This design means the daemon can only execute commands that exist in `config.json`. Even if an attacker obtains the Bearer token, they cannot execute arbitrary shell code — they can only trigger entries the owner has already defined. The worst-case scenario is that they can invoke one of your pre-approved commands, which is an acceptable risk for a personal tool.

### Why there is no TLS

TLS with a self-signed certificate would protect against passive sniffing on the LAN. The tradeoff is significant added complexity: generating and distributing a certificate, implementing certificate pinning in the Flutter app, and handling renewal. For a personal tool on a trusted home or office network, this complexity is not justified. If the threat model changes (e.g. the tool is used on a hostile public network), adding TLS is straightforward.

### Android 14 — Permission requirements

The `nsd` package uses Android's `NsdManager` API internally. `NsdManager` handles the multicast lock and all platform-level permissions internally. The only permission required in `AndroidManifest.xml` is:

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

`CHANGE_WIFI_MULTICAST_STATE` is **not** needed. This permission is required only when acquiring a `WifiManager.MulticastLock` manually — which is what raw socket-based mDNS implementations do. Because `nsd` delegates to the Android API, the platform manages this transparently.

---

## 5. PC Daemon — rofi-bridge

### Language choice

Python was chosen over Rust or C for this component. The daemon is I/O-bound (it sits idle almost all the time, wakes up to handle an HTTP request, and immediately forks a subprocess), so raw performance is irrelevant. Python's standard library provides everything needed: `http.server`, `subprocess`, `tomllib`, `socket`. The only external dependency is `zeroconf` for mDNS registration. The result is a self-contained ~120-line script with no build step.

### Configuration

The daemon reads `~/.config/rofi-bridge/config.toml` at startup:

```toml
token = "<base64-random>"
port  = 7070
```

If the file is missing or the token is the placeholder value, the daemon exits immediately with an error. This prevents accidentally running an unauthenticated instance.

### mDNS registration

At startup the daemon detects the LAN IP by opening a UDP socket toward `8.8.8.8` (no data is sent; the operating system fills in the source address via routing) and reading back the local address. This reliably identifies the interface that routes LAN traffic.

A `ServiceInfo` object is registered with `zeroconf` on that interface:

- Service type: `_rofi-bridge._tcp.local.`
- Service name: `rofi-bridge._rofi-bridge._tcp.local.`
- Address: LAN IP
- Port: configured port

The service is unregistered cleanly on `KeyboardInterrupt` or daemon shutdown.

### HTTP server

`http.server.HTTPServer` binds to the LAN IP (not `0.0.0.0`). This means the daemon is not reachable from loopback or virtual interfaces — only from the physical LAN interface. The server is single-threaded; this is intentional. The only concurrent event worth handling is one command execution at a time, and `subprocess.Popen` is non-blocking so requests return immediately after forking.

### Command execution

`GET /config` reads `config.json` from disk on each request. This ensures the app always gets the current version of the file, even if it was edited after the daemon started.

`POST /run` calls `find_command(tree, path)`, which walks the parsed JSON tree following the path list. The function returns `(cmd, cwd, env)` if the path resolves to an executable entry, or `None` otherwise. If a result is found, it is executed via `subprocess.Popen(["sh", "-c", cmd], ...)` with `DISPLAY=:0` injected into the environment. This is necessary because the daemon runs under systemd (no display environment) but the commands it launches — terminals, GUI applications — require `$DISPLAY` to find the X server.

`::cwd` paths support `~` expansion. `::env` keys are merged into the inherited environment before execution.

### Systemd integration

The daemon is installed as a user-level systemd service (`~/.config/systemd/user/rofi-bridge.service`). It starts automatically after `network-online.target` and restarts on failure with a 5-second delay. Being a user service (not a system service), it runs with the user's UID, has access to `$HOME`, and does not require `sudo`.

---

## 6. Android Application — rofi-app

### Framework

Flutter was chosen because it is the framework the developer is already using for other projects in this workspace. A Kotlin-only implementation would have been a valid alternative for a single-platform app; Flutter adds the option to run the same codebase on Linux desktop later (which would make sense for this particular tool).

### Screen flow

```
App launch
    │
    ├─ No token saved? ──→ SettingsScreen (first-run setup)
    │                              │
    │                         Token saved ──→ back to HomeScreen
    │
    └─ Token present
            │
            ├─ mDNS discovery (8s timeout)
            │       │
            │       ├─ Found ──→ save IP, fetch config ──→ MenuScreen
            │       │
            │       └─ Not found ──→ use last saved IP
            │               │
            │               ├─ No IP ever saved ──→ error + manual fallback
            │               │
            │               └─ IP saved ──→ fetch config ──→ MenuScreen
            │
            └─ Config fetch failed ──→ error screen
```

### Service discovery (DiscoveryService)

`DiscoveryService.discover()` starts an `NsdManager` discovery session via the `nsd` package. `startDiscovery` is called with `ipLookupType: IpLookupType.v4`, which instructs `NsdManager` to resolve IP addresses automatically as services are found (the `autoResolve` flag is `true` by default in nsd 4.x). When a service of type `_rofi-bridge._tcp` appears with a populated `addresses` list and `port`, the first IPv4 address is used. The result is returned via a `Completer` that times out after 8 seconds.

**nsd 4.x API note:** nsd versions prior to 4.0 required an explicit `resolve()` call to obtain IP addresses after discovery. In 4.x, `autoResolve: true` (default) performs resolution automatically, but `ipLookupType` defaults to `IpLookupType.none`, meaning no addresses are returned unless `IpLookupType.v4` or `IpLookupType.any` is specified explicitly. The manual `resolve()` call has been removed accordingly.

### Menu model (MenuNode)

`MenuNode.parseMap()` is a recursive function that mirrors the daemon's `find_command` traversal. It reads a `Map<String, dynamic>` (the decoded `config.json`) and produces a tree of `MenuNode` objects. The rules are:

- Keys starting with `::` are metadata — skipped.
- A string value → leaf node (simple command).
- An object with `::cmd` → leaf node (command with metadata).
- An object without `::cmd` → submenu node (recurse).
- `::hidden: true` → node is excluded from the tree entirely.

Each node carries its full `path` — the list of label strings from the root to that node. This is what gets sent to `POST /run`.

### Secure storage (PcService)

IP address, port, and Bearer token are stored via `FlutterSecureStorage` with `AndroidOptions(encryptedSharedPreferences: true)`. On Android this uses `EncryptedSharedPreferences` backed by Android Keystore, which ties the encryption key to the device and, on hardware-backed devices (S24 Ultra included), to the secure element.

The token is never logged, never passed to any intent, and never written to unencrypted storage.

### UI

The UI is deliberately minimal. `MenuScreen` is a `ListView` of `ListTile` widgets — tapping a submenu pushes a new `MenuScreen` onto the navigation stack; tapping a command calls `PcService.run()`. A `SnackBar` confirms success or failure. Entries with `::confirm: true` show a `showDialog` confirmation before sending the request.

The theme is Material 3 dark mode with a purple seed color — consistent with the existing terminal-heavy desktop environment.

---

## 7. API Reference

All endpoints require:
```
Authorization: Bearer <token>
```

---

### GET /config

Returns the raw content of `~/.config/rofi-menu/config.json`.

**Response:**
- `200 OK` — `Content-Type: application/json`, body is the config file.
- `401 Unauthorized` — missing or wrong token.
- `500 Internal Server Error` — config file not readable.

---

### POST /run

Executes the command at the given menu path.

**Request body:**
```json
{
  "path": ["<label1>", "<label2>", ...]
}
```

The path must resolve to a leaf node in `config.json` (a string value or an object with `::cmd`). Submenu nodes are rejected.

**Response:**
- `200 OK` — command forked successfully.
- `400 Bad Request` — path is empty, malformed, or does not resolve to a command.
- `401 Unauthorized` — missing or wrong token.

**Note:** `200` means the process was spawned, not that it completed. The daemon does not wait for the command to finish.

---

## 8. Configuration Reference

### `~/.config/rofi-bridge/config.toml`

| Field   | Type    | Required | Description                                |
|---------|---------|----------|--------------------------------------------|
| `token` | string  | yes      | Bearer token, base64-encoded 32-byte value |
| `port`  | integer | no       | Listening port. Default: `7070`            |

Example:
```toml
token = "K7x2mN9pQvR4sT1uW8yZ3aB6cD0eF5gH..."
port  = 7070
```

### `config.json` compatibility

The daemon reads the same `config.json` that `rofi-menu` uses. No additional fields are required. The daemon respects `::cmd`, `::cwd`, `::env`, `::confirm`, and `::hidden`. `::prompt`, `::theme`, and `::icons` are parsed by the app for display purposes but are not used by the daemon during execution.

---

## 9. Technology Choices & Trade-offs

### Python over Rust or C for the daemon

The daemon is a long-running process that wakes up to handle occasional HTTP requests. There is no computation, no tight loops, no performance-critical path. The bottleneck is always the time for a user to interact with the phone.

A Rust implementation would require writing or pulling in an HTTP library (`tiny_http`, `axum`), a TOML parser, and a zeroconf crate. The binary would be faster at startup and have lower memory use — neither of which matters here. The development overhead is not justified.

A C implementation would require either a third-party HTTP library (`libmicrohttpd`) or writing a minimal HTTP parser from scratch, plus a TOML parser. The existing RNM project (also C) focuses on tight process management where C is appropriate. This daemon does not share those requirements.

Python has `http.server`, `tomllib`, `subprocess`, and `socket` in the standard library. The only external dependency is `zeroconf`. The result is readable, maintainable, and fast enough.

### nsd over multicast_dns for Android

The `multicast_dns` Dart package implements mDNS via raw UDP multicast sockets. On Android, receiving multicast packets requires the application to acquire a `WifiManager.MulticastLock`. The `multicast_dns` package does not do this — it relies on the operating system to deliver multicast packets, which on Android (particularly Samsung One UI) it does not do without the lock. The result is that `multicast_dns` is unreliable on Android devices in production.

The `nsd` package delegates service discovery to Android's `NsdManager` API. `NsdManager` is the platform-provided mDNS implementation and handles the multicast lock, interface selection, and packet reception internally. It is reliable across Android versions and OEM customizations including Samsung One UI 6.1.

The package underwent a major API revision between 0.x and 4.x. In 4.x, services are automatically resolved (`autoResolve: true` by default), but IP address lookup is opt-in: the `ipLookupType` parameter defaults to `IpLookupType.none` and must be explicitly set to `IpLookupType.v4` to receive addresses. The app passes this parameter to `startDiscovery` and reads addresses directly from the discovered `Service` objects without a secondary `resolve()` call.

The trade-off is that `nsd` is Android/iOS only. If the app were extended to a Flutter desktop (Linux) client, the discovery layer would need a platform-specific branch. This is acceptable given the current scope.

### HTTP over SSH

SSH was considered as the transport for command execution, since it provides authentication and encryption out of the box and the PC already runs an `sshd`.

The reason HTTP was chosen instead:

1. SSH requires the app to embed an SSH client library (e.g. `dartssh2`) and manage key exchange, which adds significant complexity compared to `http.dart`.
2. SSH authentication with a private key stored on the phone raises its own key management questions — the key needs to be protected at least as carefully as the Bearer token.
3. The Bearer-over-HTTP approach provides equivalent authentication strength with far less code.
4. Adding TLS to the HTTP layer (if needed) is straightforward and provides the encryption benefit of SSH without the connection overhead.

### LAN-only over VPN mesh (Tailscale / ZeroTier)

Tailscale and ZeroTier solve the problem of reaching a device across different networks (PC at home, phone on mobile data). They work by maintaining a coordination server that both devices authenticate with, establishing a direct or relayed WireGuard tunnel between them.

The decision not to use them in this design is deliberate:

- They introduce a third-party service dependency. The coordination server must be reachable; if it is down, the app cannot connect even when the PC and phone are on the same network.
- They require a running background service on the PC at all times.
- The primary use case is launching desktop applications and running scripts while physically near the PC — i.e., on the same LAN. Remote access from a different network is a secondary use case that can be added by installing Tailscale or ZeroTier independently of this project.

The mDNS + manual IP fallback design works correctly on any network without any account, without any background service beyond the daemon itself, and without any dependency on internet connectivity.

---

## 10. Deployment

### PC side

```bash
cd ~/Scrivania/Sfizi/Progetti/SVA/rofi-bridge
chmod +x setup.sh
./setup.sh
```

`setup.sh` creates a Python virtual environment at `~/.config/rofi-bridge/venv`, installs `zeroconf`, generates a random token, writes `config.toml`, and installs and enables the systemd user service. The token is printed to stdout at the end; copy it into the app.

To verify the daemon is running:
```bash
systemctl --user status rofi-bridge
journalctl --user -u rofi-bridge -f
```

### Android side

**Prerequisites:**

- Flutter 3.27.4 at `~/.local/share/flutter/`, wrapper at `~/.local/bin/flutter`
- Android SDK at `~/Android/sdk/` with `build-tools/34.0.0` and `platforms/android-34`
- `ANDROID_HOME=~/Android/sdk` must be set in the shell environment

**Initial project setup** (already done; documented for reference):

```bash
# Create Flutter scaffold in a temp dir, then copy android/ into rofi-app/
flutter create /tmp/rofi-app-scaffold --org com.giovann --project-name rofi_app
cp -r /tmp/rofi-app-scaffold/android SVA/rofi-app/
```

Edit `android/app/src/main/AndroidManifest.xml` — add before `<application>`:
```xml
<uses-permission android:name="android.permission.INTERNET" />
```

Edit `android/app/build.gradle` — override Flutter defaults:
```groovy
minSdk = 23     // required by flutter_secure_storage
targetSdk = 34  // Android 14
```

Build and install:
```bash
export ANDROID_HOME="$HOME/Android/sdk"
flutter pub get
flutter build apk --release
adb install build/app/outputs/flutter-apk/app-release.apk
```

**First build note:** Gradle downloads its distribution (~191MB) on the first run. If the download stalls (the `.part` file stops growing), kill the flutter process, remove the partial file at `~/.gradle/wrapper/dists/gradle-8.3-all/*/gradle-8.3-all.zip.part`, and re-download manually with `curl -L -o <path> <url>`. Subsequent builds use the cached Gradle and complete in ~2 minutes.

**ADB wireless debugging (Android 11+):** If the USB connection is unreliable, use Settings → Developer Options → Wireless Debugging → "Pair device with pairing code". The IP shown in the wireless debugging screen is the phone's current Wi-Fi IP; run `adb pair <ip>:<port> <code>` then `adb connect <ip>:<debug-port>`. Both the PC and phone must be on the same subnet for this to work.

### First run

1. Open the app — it will prompt for the Settings screen (no token saved).
2. Paste the token printed by `setup.sh`.
3. Leave the IP field empty (mDNS handles discovery automatically).
4. Save — the app discovers the PC and loads the menu.

If discovery fails: open Settings and enter the PC's current LAN IP manually. Find it on the PC with `ip addr show | grep "inet "`.

### Samsung One UI — Battery optimization

One UI 6.1 can kill background processes aggressively. If the app fails to discover the PC on subsequent launches:

`Settings → Apps → Rofi Remote → Battery → Unrestricted`

This prevents One UI from terminating the app's network operations before the mDNS query completes.
