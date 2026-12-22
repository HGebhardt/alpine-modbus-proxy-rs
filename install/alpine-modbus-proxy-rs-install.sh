#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Hendrik Gebhardt
# License: MIT | https://github.com/community-scripts/ProxmoxVE/raw/main/LICENSE
# Source: https://github.com/tiagocoutinho/modbus-proxy-rs

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
# libgcc stays: the musl-linked Rust binary needs it at runtime
$STD apk add --no-cache libgcc
msg_ok "Installed Dependencies"

msg_info "Installing Build Toolchain"
# git is only needed for the last-resort build from the git repository
$STD apk add --no-cache --virtual .build-deps \
  build-base \
  cargo \
  git
msg_ok "Installed Build Toolchain"

msg_info "Building Modbus Proxy RS (takes a few minutes)"
# The crates.io release dates from 2022. Try the pinned dependency set first,
# then current dependency versions, then the git master branch.
BUILD_SOURCE="crates.io, locked"
if ! $STD cargo install modbus-proxy-rs --locked --root /usr/local; then
  BUILD_SOURCE="crates.io, current dependencies"
  if ! $STD cargo install modbus-proxy-rs --root /usr/local; then
    BUILD_SOURCE="git master"
    $STD cargo install --git https://github.com/tiagocoutinho/modbus-proxy-rs --root /usr/local
  fi
fi
if [[ ! -x /usr/local/bin/modbus-proxy-rs ]]; then
  msg_error "Build finished but /usr/local/bin/modbus-proxy-rs is missing"
  exit 1
fi
msg_ok "Built Modbus Proxy RS (${BUILD_SOURCE})"

msg_info "Removing Build Toolchain"
$STD apk del .build-deps
rm -rf /root/.cargo /root/.rustup
msg_ok "Removed Build Toolchain"

msg_info "Configuring Modbus Proxy RS"
cat <<'EOF' >/etc/modbus-proxy.yml
# One entry per Modbus device.
# modbus.url  = the real device
# listen.bind = where clients connect to this proxy (every device needs its own port)
#
# Devices that accept only one TCP client: let ONLY this proxy connect to the
# device and point every client (Home Assistant, evcc, ...) at this container.
devices:
- modbus:
    url: 192.168.23.228:502
  listen:
    bind: 0:502
EOF

# Log level for the service (upstream default is "warn")
cat <<'EOF' >/etc/conf.d/modbus-proxy-rs
export RUST_LOG=warn
EOF
msg_ok "Configured Modbus Proxy RS"

msg_info "Enabling Modbus Proxy RS Service"
cat <<'EOF' >/etc/init.d/modbus-proxy-rs
#!/sbin/openrc-run
description="Modbus TCP proxy"
command="/usr/local/bin/modbus-proxy-rs"
command_args="-c /etc/modbus-proxy.yml"
supervisor="supervise-daemon"
output_log="/var/log/modbus-proxy-rs.log"
error_log="/var/log/modbus-proxy-rs.log"

# Keep retrying every 5 seconds, e.g. while the device is still busy or offline.
# supervise-daemon would otherwise give up after 10 respawns within 60 seconds.
respawn_delay=5
respawn_max=0

depend() {
    need net
}
EOF
chmod +x /etc/init.d/modbus-proxy-rs
$STD rc-update add modbus-proxy-rs default
msg_ok "Enabled Modbus Proxy RS Service"

msg_info "Starting Modbus Proxy RS"
$STD rc-service modbus-proxy-rs start
msg_ok "Started Modbus Proxy RS"

motd_ssh
customize
cleanup_lxc
