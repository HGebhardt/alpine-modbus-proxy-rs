# Alpine-Modbus-Proxy-RS – Proxmox VE LXC helper script

Creates a minimal Alpine Linux LXC on Proxmox VE that runs
[modbus-proxy-rs](https://github.com/tiagocoutinho/modbus-proxy-rs), a Modbus TCP proxy written in Rust.

Many Modbus devices (PLCs, inverters, batteries, energy meters, heat pumps) accept only one TCP client at a
time. The proxy keeps a single connection to the device and lets any number of clients talk to it. Requests
are queued over that one connection, so messages from different clients never get mixed up.

```
 client A ─┐
 client B ─┼──► LXC :502  ──►  modbus-proxy-rs  ──►  device 192.168.1.50:502
 client C ─┘                    (one connection)
```

A plain TCP forwarder (for example a reverse proxy's stream proxy) does not solve this. It opens one
upstream connection per client connection, so the device still sees several clients and refuses all but one.

Built with the conventions of the [community-scripts](https://community-scripts.org/docs/install/readme)
engine (`ct/` script on the host, `install/` script inside the container).

> **Status:** unofficial and not part of the community-scripts catalog. The build, the proxy and the OpenRC
> service were tested in an `alpine:3.24` container, but the Proxmox install flow has not been run on a real
> host yet.

## Files

| File                                          | Runs on         | Purpose                                              |
| --------------------------------------------- | --------------- | ---------------------------------------------------- |
| `ct/alpine-modbus-proxy-rs.sh`                | Proxmox host    | Creates the LXC, defines defaults, `update` function |
| `install/alpine-modbus-proxy-rs-install.sh`   | Inside the LXC  | Builds the app, writes config and OpenRC service     |

## Defaults

| Setting      | Value        | Notes                                                             |
| ------------ | ------------ | ----------------------------------------------------------------- |
| OS           | Alpine 3.24  | `var_os` / `var_version`                                          |
| CPU          | 1 core       |                                                                   |
| RAM          | 1024 MB      | Only needed for the Rust build; 128–256 MB is enough at runtime   |
| Disk         | 3 GB         | The Rust toolchain is removed after the build                     |
| Unprivileged | yes          |                                                                   |

Override any of them on the command line, e.g. `var_ram=2048 var_disk=4 bash -c "..."`.

After the install you can lower the RAM (`pct set <CTID> -memory 256`). `update` only checks free disk space,
not RAM, because it builds nothing. The `arm64` option is on: the build, the proxy and the service were
tested on aarch64 Alpine 3.24 (in a container, not yet in an LXC).

## Installation

The scripts are not in the official repository, so the engine has to be told where to find them. The shortest
way is Option B, a single command that runs the scripts straight from this repository. Check the Alpine
template first:

```bash
pveam update
pveam available --section system | grep alpine
```

If 3.24 is not listed, add `var_version=<newest listed version>` to the command below.

### Option A: run from a copy on the Proxmox host

Works without GitHub, also for a private repository. Copy this folder to the host and run the `ct` script
from it. A stock Proxmox VE has no `git`, so copy from your own machine:

```bash
rsync -a --exclude .git --exclude .DS_Store ./ root@<PVE-HOST>:/root/alpine-modbus-proxy-rs/
ssh root@<PVE-HOST>
bash /root/alpine-modbus-proxy-rs/ct/alpine-modbus-proxy-rs.sh
```

(`scp -r ct install root@<PVE-HOST>:/root/alpine-modbus-proxy-rs/` does the same if the target folder exists.
After `apt install git` on the host, `git clone https://github.com/HGebhardt/alpine-modbus-proxy-rs` works too.)

The engine walks up from the script to the first folder that contains `ct/` and `install/` and reads the
install script from there. Uncommitted changes are included. Only the engine itself is downloaded from
GitHub. Keep the `ct/` and `install/` folders together.

The container's `update` command works differently with this option, see [Updating](#updating).

### Option B: run from GitHub

This repository is public, so the host can run the scripts directly from it:

```bash
export COMMUNITY_SCRIPTS_URL=https://raw.githubusercontent.com/HGebhardt/alpine-modbus-proxy-rs/main
bash -c "$(curl -fsSL "$COMMUNITY_SCRIPTS_URL/ct/alpine-modbus-proxy-rs.sh")"
```

Both lines are needed. Without `COMMUNITY_SCRIPTS_URL` the `ct` script comes from this repository, but the
install script is still looked up in the official one and fails. For a fork or another branch, change the
URL to `https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/YOUR_BRANCH`. The repository needs `ct/` and
`install/` at its top level.

The engine builds every script URL as `$COMMUNITY_SCRIPTS_URL/<path>`, so any repository with this layout
should work, not only a fork of [community-scripts/ProxmoxVE](https://github.com/community-scripts/ProxmoxVE).
A ProxmoxVE fork is the documented case; a plain repository like this one has not been tested on a host yet.
The container remembers this URL, so `update` works afterwards.

Raw URLs of a private repository return 404, so use Option A for those.

Details: [Running from a fork or branch](https://community-scripts.org/docs/guides/source_origin) and
[Testing from a fork](https://community-scripts.org/docs/contribution/fork_setup).

### First run and unattended runs

Put `dev_mode="trace,keep,logs" var_verbose="yes"` in front of the command for a first run. A failed
container is then kept for inspection instead of being deleted. Add `mode=default` to skip the menu and use
the defaults.

### What the install script does

1. Installs `libgcc` (runtime dependency of the musl-linked binary).
2. Installs `cargo`, `build-base` and `git` as a temporary virtual package (`.build-deps`).
3. Builds the app into `/usr/local`, trying in order, and stops at the first that works:
   1. `cargo install modbus-proxy-rs --locked` (crates.io release, pinned dependencies)
   2. `cargo install modbus-proxy-rs` (crates.io release, current dependency versions)
   3. `cargo install --git https://github.com/tiagocoutinho/modbus-proxy-rs` (git master)

   The GitHub repository publishes no release binaries, which is why it builds from source. The summary
   line after the build names the method that worked.
4. Checks that `/usr/local/bin/modbus-proxy-rs` exists, then removes the toolchain and `/root/.cargo`.
5. Writes `/etc/modbus-proxy.yml` (starting config) and `/etc/conf.d/modbus-proxy-rs` (log level).
6. Creates and starts the OpenRC service `modbus-proxy-rs`. It is supervised and restarts on a crash every
   5 seconds, without a retry limit.

## Configuration

The installer writes a starting config with the placeholder device `192.168.1.50:502`, listening on port 502
on the LXC. Replace the address with your real device before expecting anything to work. Edit it inside the
container (`pct enter <CTID>`):

```yaml
devices:
- modbus:
    url: 192.168.1.50:502   # the real Modbus device
  listen:
    bind: 0:502               # port clients connect to on the LXC
- modbus:
    url: 192.168.1.51:502
  listen:
    bind: 0:503               # every device needs its own listen port
```

Then restart:

```bash
rc-service modbus-proxy-rs restart
```

Point your Modbus clients at `<LXC-IP>:502` instead of the device. The YAML and TOML formats are both
supported by the app; see the [upstream README](https://github.com/tiagocoutinho/modbus-proxy-rs#readme).

## Typical use: a device that allows only one client

Example: a battery that talks Modbus TCP to Home Assistant and should also be readable by a second client.
The order matters, because the device only has one slot and the first one to connect keeps it.

1. Disable the existing direct entry in the client (in Home Assistant: Settings → Devices & Services →
   the integration's menu → Disable). Wait a minute so the device releases the slot.
2. Create the LXC and check the device address in `/etc/modbus-proxy.yml`.
3. Check that the proxy answers: `nc -vz <LXC-IP> 502` should succeed.
4. Add the client again, now with `<LXC-IP>` and port 502. Keep the same unit ID and device settings as
   before, since the proxy passes requests through unchanged.
5. Point every other client at the LXC too.

After this, a direct connection to the device from anywhere else is refused, for example
`nc -vz 192.168.1.50 502`. That is expected, because the proxy holds the slot.

## Operation

| Task                | Command                                           |
| ------------------- | ------------------------------------------------- |
| Status              | `rc-service modbus-proxy-rs status`               |
| Start / stop        | `rc-service modbus-proxy-rs start` / `stop`       |
| Logs                | `tail -f /var/log/modbus-proxy-rs.log`            |
| Enable at boot      | already enabled (`rc-update add … default`)       |

### Log level

The installer sets `export RUST_LOG=warn` in `/etc/conf.d/modbus-proxy-rs`, which is also the upstream
default. For more detail, change it to `debug` and restart the service. The log file is not rotated, so do
not leave `debug` on permanently.

## Updating

Run `update` inside the container. It stops the service, runs `apk -U upgrade` and starts it again.

`update` downloads `ct/alpine-modbus-proxy-rs.sh` from the repository the container was built from, which is
the `COMMUNITY_SCRIPTS_URL` of the install run. It works after Option B. After Option A it works only if
that variable was set as well; otherwise it looks in the official repository and reports
`No update script found`. In that case run the three steps by hand:

```bash
rc-service modbus-proxy-rs stop
apk -U upgrade
rc-service modbus-proxy-rs start
```

The application itself is built from the crates.io release 1.0.0 (published January 2022), so there is no
newer release to pull. To rebuild manually, for example from the git master branch:

```bash
rc-service modbus-proxy-rs stop
apk add --no-cache --virtual .build-deps build-base cargo git
cargo install --git https://github.com/tiagocoutinho/modbus-proxy-rs --root /usr/local --force
apk del .build-deps && rm -rf /root/.cargo
rc-service modbus-proxy-rs start
```

The container needs about 1 GB RAM for this.

## Troubleshooting

| Symptom                                   | Likely cause / fix                                                                                              |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| Install fails during the build            | All three build methods failed. Read the end of the install log (see below) and send it to the maintainer.      |
| Out-of-memory during build                | Raise `var_ram` (e.g. `var_ram=2048`) or add swap to the container.                                             |
| Template download fails                   | The Alpine version is not available. Run the `pveam` check above and set `var_version`.                         |
| Install script not found (404)            | `COMMUNITY_SCRIPTS_URL` is missing, or the branch was not pushed.                                               |
| Log shows connection errors to the device | Another client holds the device's only slot. Disable it, wait a minute, then restart the service.               |
| Service keeps restarting                  | Check `/var/log/modbus-proxy-rs.log`. Usually a wrong device URL, an unreachable device or a YAML syntax error. |
| Clients cannot connect                    | Verify the `listen.bind` port, and check Proxmox / LXC firewall rules for that port.                            |

Read the install log of a kept container from the Proxmox host:

```bash
pct exec <CTID> -- sh -c 'tail -n 50 /root/.install-*.log'
```

Remove the kept container with `pct destroy <CTID>` before retrying.

## Notes

- The service runs as root inside the unprivileged container. This allows binding to the standard
  Modbus port 502 without extra capabilities.
- The proxy keeps running when the device is unreachable at start or drops the connection later. It
  reconnects and retries the request on its own (tested against a fake single-client device). A client
  that sends a request while the device is down gets its connection closed without a reply. The restart
  settings of the service only matter if the process itself crashes.
- Modbus has no authentication, and the proxy forwards writes. Anyone who can reach port 502 on the LXC
  can control the device. Restrict access with the Proxmox firewall if the network is not fully trusted.
- modbus-proxy-rs is licensed GPL-3.0-or-later. The scripts in this folder follow the MIT convention of
  the community-scripts repository.
- Upstream: <https://github.com/tiagocoutinho/modbus-proxy-rs> ·
  crate: <https://crates.io/crates/modbus-proxy-rs>
