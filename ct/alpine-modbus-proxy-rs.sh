#!/usr/bin/env bash
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Hendrik Gebhardt
# License: MIT | https://github.com/community-scripts/ProxmoxVE/raw/main/LICENSE
# Source: https://github.com/tiagocoutinho/modbus-proxy-rs

APP="Alpine-Modbus-Proxy-RS"
var_tags="${var_tags:-alpine;modbus;proxy}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-1024}" # needed for the cargo build only
var_disk="${var_disk:-3}"
var_os="${var_os:-alpine}"
var_version="${var_version:-3.24}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage

  if [[ ! -x /usr/local/bin/modbus-proxy-rs ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  # The app is pinned to the crates.io release (no GitHub releases exist),
  # so "update" means OS package updates only.
  msg_info "Stopping Service"
  $STD rc-service modbus-proxy-rs stop
  msg_ok "Stopped Service"

  msg_info "Updating Alpine packages"
  $STD apk -U upgrade
  msg_ok "Updated Alpine packages"

  msg_info "Starting Service"
  $STD rc-service modbus-proxy-rs start
  msg_ok "Started Service"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Check the device address in /etc/modbus-proxy.yml, then restart with 'rc-service modbus-proxy-rs restart'.${CL}"
echo -e "${INFO}${YW}Let only this proxy connect to the device. Point all Modbus clients at:${CL}"
echo -e "${GATEWAY}${BGN}${IP}:502${CL}"
