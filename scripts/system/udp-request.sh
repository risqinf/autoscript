#!/usr/bin/env bash
# ========================================================
# Project: Autoscript VPN by risqinf
# Description: UDP Request (SocksIP) management layer
#              Official engine, default OFF: binary + config are installed
#              but the service is never started and no port is opened
#              until the operator explicitly runs `udp-request enable`.
# License: Apache License 2.0 (see LICENSE file)
# Repository: https://github.com/risqinf/autoscript
# ========================================================
[[ -f /usr/local/sbin/lib/common.sh ]] && . /usr/local/sbin/lib/common.sh || . "$(dirname "$0")/../lib/common.sh"

require_root

UDPREQ_DIR="/etc/udp-request"
UDPREQ_BIN="/usr/local/bin/udp-request"
UDPREQ_UNIT="/etc/systemd/system/udp-request.service"
UDPREQ_EXCLUDE_FILE="${UDPREQ_DIR}/exclude"
UDPREQ_ENABLED_FILE="${UDPREQ_DIR}/enabled"
UDPREQ_PORT="36712"

# Official SocksIP UDP-Request engine (upstream prjkt-nv404/UDP-Request-Manager).
# The binary is vendored in our own repo (bin/udp-request-linux-amd64) and
# SHA-256 pinned so no third-party link is ever fetched and any tampered copy
# is rejected.
UDPREQ_ASSET="udp-request-linux-amd64"
UDPREQ_URL="https://raw.githubusercontent.com/risqinf/autoscript/main/bin/${UDPREQ_ASSET}"
UDPREQ_RELEASE_URL="https://github.com/risqinf/autoscript/releases/latest/download/${UDPREQ_ASSET}"
UDPREQ_SHA256="b5d5df81ebfcc331ac523fdaebd18d56b1bb52e40a4ff9f3dbe878cc3c451563"

# UDP services that must never be hijacked by the engine's PREROUTING redirect:
# SlowDNS (53/5300 + xray instances), QUIC, OpenVPN, BadVPN UDPGW, WireGuard.
UDPREQ_DEFAULT_EXCLUDE="53,5300,5301,5302,5303,443,8443,1194,2200,7100,7200,7300,51820"

udpreq_is_installed() {
  [[ -x "$UDPREQ_BIN" ]]
}

udpreq_is_enabled() {
  [[ -f "$UDPREQ_ENABLED_FILE" && -f "$UDPREQ_UNIT" ]]
}

udpreq_exclude() {
  [[ -s "$UDPREQ_EXCLUDE_FILE" ]] && cat "$UDPREQ_EXCLUDE_FILE" | tr -d '[:space:]' || echo "$UDPREQ_DEFAULT_EXCLUDE"
}

# Resolve public IP + primary egress interface for -ip= / -net=.
udpreq_detect_net() {
  local ip iface
  iface=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i=="dev") print $(i+1); exit}')
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i=="src") print $(i+1); exit}')
  [[ -z "$ip" ]] && ip=$(get_ip)
  [[ -z "$iface" ]] && iface="eth0"
  echo "${ip} ${iface}"
}

# Fetch + verify + install the official engine binary.
udpreq_fetch_binary() {
  local tmp
  tmp=$(mktemp -d /tmp/udp-req.XXXXXX)
  chmod 700 "$tmp"

  local ok=0
  local source
  for source in \
    "/usr/local/share/autoscript/bin/${UDPREQ_ASSET}" \
    "$UDPREQ_RELEASE_URL" \
    "$UDPREQ_URL"; do
    if [[ "$source" == http* ]]; then
      curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 10 --max-time 120 \
        -o "${tmp}/udp-request" "$source" 2>/dev/null || continue
    else
      [[ -s "$source" ]] || continue
      cp -f "$source" "${tmp}/udp-request"
    fi
    local act
    act=$(sha256sum "${tmp}/udp-request" 2>/dev/null | awk '{print $1}')
    if [[ "$act" == "$UDPREQ_SHA256" ]]; then
      install -m 0755 "${tmp}/udp-request" "$UDPREQ_BIN"
      ok=1
      break
    fi
  done

  rm -rf "$tmp"
  if [[ "$ok" -ne 1 ]]; then
    err "Failed to fetch UDP Request engine (SHA-256 ${UDPREQ_SHA256} not matched)."
    return 1
  fi
  ok "UDP Request engine verified (SHA-256) and installed."
}

# libxcrypt.so.1 dependency (engine is dynamically linked against it).
udpreq_install_deps() {
  if ! ldconfig -p 2>/dev/null | grep -q "libcrypt.so.1"; then
    dnf install -y libxcrypt-compat >/dev/null 2>&1 || true
  fi
}

# Install binaries/config only. Never enables, never opens ports (default OFF).
udpreq_install() {
  ui_header "UDP REQUEST INSTALLATION"
  info "Installing UDP Request (SocksIP) engine (service stays OFF)..."

  mkdir -p "$UDPREQ_DIR"
  chmod 700 "$UDPREQ_DIR"

  udpreq_install_deps

  if ! udpreq_is_installed; then
    udpreq_fetch_binary || return 1
  else
    ok "UDP Request engine already installed."
  fi

  if [[ ! -s "$UDPREQ_EXCLUDE_FILE" ]]; then
    echo "$UDPREQ_DEFAULT_EXCLUDE" > "$UDPREQ_EXCLUDE_FILE"
  fi
  chmod 600 "$UDPREQ_EXCLUDE_FILE"

  info "UDP Request is installed but disabled by default."
  info "Run 'udp-request enable' (or use the menu) to activate the service."
}

# Write the systemd unit with the effective flags and start the engine.
udpreq_write_unit() {
  read -r pub_ip iface <<< "$(udpreq_detect_net)"
  local exclude
  exclude=$(udpreq_exclude)

  cat > "$UDPREQ_UNIT" <<EOF
[Unit]
Description=UDP Request (SocksIP) Tunnel Engine
Documentation=https://github.com/risqinf/autoscript
After=network.target
Wants=network.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE CAP_SYS_MODULE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE CAP_SYS_MODULE
NoNewPrivileges=false
ExecStart=${UDPREQ_BIN} -ip=${pub_ip} -net=${iface} -exclude=${exclude} -mode=system
Restart=always
RestartSec=3s
LimitNOFILE=1048576
LimitNPROC=65535

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
}

udpreq_apply_firewall() {
  if command -v firewall-cmd &>/dev/null && svc_active firewalld; then
    firewall-cmd --add-port=${UDPREQ_PORT}/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  if command -v iptables &>/dev/null; then
    if ! iptables -C INPUT -p udp --dport "$UDPREQ_PORT" -j ACCEPT 2>/dev/null; then
      iptables -I INPUT -p udp --dport "$UDPREQ_PORT" -j ACCEPT 2>/dev/null || true
    fi
  fi
}

udpreq_remove_firewall() {
  if command -v firewall-cmd &>/dev/null && svc_active firewalld; then
    firewall-cmd --remove-port=${UDPREQ_PORT}/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  if command -v iptables &>/dev/null; then
    while iptables -C INPUT -p udp --dport "$UDPREQ_PORT" -j ACCEPT 2>/dev/null; do
      iptables -D INPUT -p udp --dport "$UDPREQ_PORT" -j ACCEPT 2>/dev/null || break
    done
  fi
}

udpreq_enable() {
  if ! udpreq_is_installed; then
    info "UDP Request engine not installed yet. Installing..."
    udpreq_install || return 1
  fi

  ui_header "ENABLE UDP REQUEST (SOCKSIP)"
  read -r pub_ip iface <<< "$(udpreq_detect_net)"
  info "Public IP     : ${pub_ip}"
  info "Interface     : ${iface}"
  info "Listen port   : ${UDPREQ_PORT}/udp"
  info "Exclude ports : $(udpreq_exclude)"
  info "Auth mode     : system (PAM — SSH accounts)"

  udpreq_write_unit || return 1
  udpreq_apply_firewall
  systemctl enable udp-request >/dev/null 2>&1
  systemctl restart udp-request

  if svc_active udp-request; then
    touch "$UDPREQ_ENABLED_FILE"
    chmod 600 "$UDPREQ_ENABLED_FILE"
    ok "UDP Request engine enabled and running."
  else
    err "UDP Request service failed to start. Check: journalctl -u udp-request"
    return 1
  fi
}

udpreq_disable() {
  if [[ ! -f "$UDPREQ_UNIT" && ! -d "$UDPREQ_DIR" ]]; then
    warn "UDP Request is not installed."
    return 1
  fi
  systemctl stop udp-request >/dev/null 2>&1
  systemctl disable udp-request >/dev/null 2>&1
  rm -f "$UDPREQ_UNIT" "$UDPREQ_ENABLED_FILE"
  systemctl daemon-reload
  udpreq_remove_firewall
  ok "UDP Request service stopped, disabled and firewall port closed."
}

udpreq_start() {
  if ! udpreq_is_enabled; then
    warn "UDP Request is not enabled. Run 'udp-request enable' first."
    return 1
  fi
  systemctl start udp-request
  if svc_active udp-request; then
    udpreq_apply_firewall
    ok "UDP Request service started."
  else
    err "Failed to start UDP Request. Check: journalctl -u udp-request"
  fi
}

udpreq_stop() {
  systemctl stop udp-request
  udpreq_remove_firewall
  ok "UDP Request service stopped."
}

udpreq_restart() {
  if ! udpreq_is_enabled; then
    warn "UDP Request is not enabled."
    return 1
  fi
  udpreq_write_unit
  udpreq_apply_firewall
  systemctl restart udp-request
  if svc_active udp-request; then
    ok "UDP Request service restarted."
  else
    err "Failed to restart UDP Request."
  fi
}

udpreq_set_exclude() {
  local input="${1:-}"
  if [[ -z "$input" ]]; then
    echo -ne "   ${CYAN}UDP ports to exclude (comma separated) [$(udpreq_exclude)] : ${NC}"
    read -r input
  fi
  input="${input// /}"
  [[ -z "$input" ]] && input="$UDPREQ_DEFAULT_EXCLUDE"
  if ! [[ "$input" =~ ^[0-9]+(,[0-9]+)*$ ]]; then
    err "Invalid exclude list (numbers only, comma separated)."
    return 1
  fi
  echo "$input" > "$UDPREQ_EXCLUDE_FILE"
  chmod 600 "$UDPREQ_EXCLUDE_FILE"
  ok "Exclude list saved: ${input}"
  if udpreq_is_enabled; then
    info "Restarting service to apply the new exclude list..."
    udpreq_restart
  fi
}

udpreq_info() {
  local status_badge
  if udpreq_is_enabled && svc_active udp-request; then
    status_badge="${GREEN}[ ON ]${NC}"
  else
    status_badge="${RED}[ OFF ]${NC}"
  fi
  local installed="no"
  udpreq_is_installed && installed="yes"

  ui_header "UDP REQUEST (SOCKSIP) INFORMATION"
  ui_status "Service " "$status_badge"
  ui_kv "Installed" "$installed"
  ui_kv "Engine" "/usr/local/bin/udp-request (official, SHA-256 pinned)"
  ui_kv "Port" "${UDPREQ_PORT}/udp"
  ui_kv "Auth mode" "system (PAM — SSH accounts)"
  ui_kv "Exclude" "$(udpreq_exclude)"
  ui_kv "Default" "OFF after install (no unit, no open port)"
  ui_rule
}

udpreq_uninstall() {
  ui_header "UNINSTALL UDP REQUEST"
  echo -ne "   ${YELLOW}Confirm to remove UDP Request engine? [y/N] : ${NC}"
  read -r confirm
  if [[ ! "$confirm" =~ ^[yY]$ ]]; then
    warn "Cancelled."
    return 0
  fi

  systemctl stop udp-request >/dev/null 2>&1
  systemctl disable udp-request >/dev/null 2>&1
  rm -f "$UDPREQ_UNIT" "$UDPREQ_ENABLED_FILE"
  systemctl daemon-reload
  udpreq_remove_firewall
  rm -f "$UDPREQ_BIN"
  rm -rf "$UDPREQ_DIR"

  ok "UDP Request engine uninstalled completely."
}

# CLI dispatcher
case "${1:-}" in
  install)     udpreq_install ;;
  enable)      udpreq_enable ;;
  disable)     udpreq_disable ;;
  start)       udpreq_start ;;
  stop)        udpreq_stop ;;
  restart)     udpreq_restart ;;
  exclude)     udpreq_set_exclude "${2:-}" ;;
  info|status) udpreq_info ;;
  uninstall)   udpreq_uninstall ;;
  *)
    if command -v menu-udp-request &>/dev/null; then
      menu-udp-request
    elif [[ -f /usr/local/sbin/menu/menu-udp-request.sh ]]; then
      /usr/local/sbin/menu/menu-udp-request.sh
    elif [[ -f "$(dirname "$0")/../menu/menu-udp-request.sh" ]]; then
      "$(dirname "$0")/../menu/menu-udp-request.sh"
    else
      udpreq_info
    fi
    ;;
esac
