#!/usr/bin/env bash
# ========================================================
# Project: Autoscript VPN by risqinf
# Description: SlowDNS (DNSTT) Server Management
# License: Apache License 2.0 (see LICENSE file)
# Repository: https://github.com/risqinf/autoscript
# ========================================================
[[ -f /usr/local/sbin/lib/common.sh ]] && . /usr/local/sbin/lib/common.sh || . "$(dirname "$0")/../lib/common.sh"

require_root

SLOWDNS_DIR="/etc/slowdns"
SLOWDNS_KEY="${SLOWDNS_DIR}/server.key"
SLOWDNS_PUB="${SLOWDNS_DIR}/server.pub"
SLOWDNS_NS="${SLOWDNS_DIR}/nameserver"
SLOWDNS_CORE_FILE="${SLOWDNS_DIR}/core"
SLOWDNS_BIN="/usr/local/bin/dnstt-server"
SLOWDNS_SERVICE="/etc/systemd/system/slowdns.service"
SLOWDNS_GIT_URL="https://www.bamsoftware.com/git/dnstt.git"

# Normalize active SlowDNS core identifier ("epro" or "dnstt")
slowdns_get_core() {
  local c
  c=$(cat "$SLOWDNS_CORE_FILE" 2>/dev/null | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
  case "$c" in
    epro) echo "epro" ;;
    *)    echo "dnstt" ;;
  esac
}

slowdns_core_label() {
  case "$(slowdns_get_core)" in
    epro) echo "ePro Dev Core (HTTP Custom: TXT/NULL/ST/FT/RX/VX)" ;;
    *)    echo "Core Build Sendiri (Official DNSTT)" ;;
  esac
}

# Check if SlowDNS binary & keys are installed
slowdns_is_installed() {
  [[ -x "$SLOWDNS_BIN" && -f "$SLOWDNS_KEY" && -f "$SLOWDNS_PUB" && -f "$SLOWDNS_NS" ]]
}

# Apply firewall rules (redirect 53/udp -> 5300/udp)
slowdns_apply_firewall() {
  if command -v firewall-cmd &>/dev/null && svc_active firewalld; then
    firewall-cmd --add-port=53/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --add-port=5300/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --add-forward-port=port=53:proto=udp:toport=5300 --permanent >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi

  # Fallback / redundant direct iptables rules
  if command -v iptables &>/dev/null; then
    if ! iptables -C INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null; then
      iptables -I INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null || true
    fi
    if ! iptables -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null; then
      iptables -t nat -I PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null || true
    fi
  fi
}

# Remove firewall rules
slowdns_remove_firewall() {
  if command -v firewall-cmd &>/dev/null && svc_active firewalld; then
    firewall-cmd --remove-forward-port=port=53:proto=udp:toport=5300 --permanent >/dev/null 2>&1 || true
    firewall-cmd --remove-port=5300/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi

  if command -v iptables &>/dev/null; then
    while iptables -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null; do
      iptables -t nat -D PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null || break
    done
    while iptables -C INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null; do
      iptables -D INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null || break
    done
  fi
}

# Generate keypair
slowdns_gen_keys() {
  mkdir -p "$SLOWDNS_DIR"; chmod 700 "$SLOWDNS_DIR"
  rm -f "$SLOWDNS_KEY" "$SLOWDNS_PUB"

  "$SLOWDNS_BIN" -gen-key -privkey-file "$SLOWDNS_KEY" -pubkey-file "$SLOWDNS_PUB" >/dev/null 2>&1
  if [[ ! -s "$SLOWDNS_KEY" || ! -s "$SLOWDNS_PUB" ]]; then
    err "Failed to generate SlowDNS keys."
    return 1
  fi
  chmod 600 "$SLOWDNS_KEY"
  chmod 644 "$SLOWDNS_PUB"
  ok "SlowDNS keypair generated successfully."
}

# Create systemd service unit
slowdns_setup_service() {
  local ns
  ns=$(cat "$SLOWDNS_NS" 2>/dev/null | tr -d '\r\n')
  if [[ -z "$ns" ]]; then
    err "Nameserver not configured."
    return 1
  fi

  local active_core exec_cmd
  active_core=$(slowdns_get_core)
  if [[ "$active_core" == "epro" ]]; then
    exec_cmd="${SLOWDNS_BIN} -udp :5300 -record-type auto -privkey-file ${SLOWDNS_KEY} ${ns} 127.0.0.1:109"
  else
    exec_cmd="${SLOWDNS_BIN} -udp :5300 -privkey-file ${SLOWDNS_KEY} ${ns} 127.0.0.1:109"
  fi

  cat > "$SLOWDNS_SERVICE" <<EOF
[Unit]
Description=SlowDNS Tunnel Server (${active_core^^})
After=network.target dropbear.service
Documentation=https://github.com/risqinf/autoscript
StartLimitIntervalSec=0

[Service]
Type=simple
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=${exec_cmd}
Restart=always
RestartSec=1s
LimitNOFILE=1048576
LimitNPROC=65535
LimitMEMLOCK=infinity
LimitFSIZE=infinity
LimitAS=infinity
LimitCORE=0
TasksMax=infinity

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable slowdns >/dev/null 2>&1
}

# Prompt user to choose SlowDNS core ("epro" or "dnstt")
slowdns_prompt_core() {
  local arg_core="${1:-}"
  arg_core=$(echo "$arg_core" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
  if [[ "$arg_core" == "epro" || "$arg_core" == "dnstt" ]]; then
    echo "$arg_core"
    return 0
  fi

  echo "" >&2
  echo -e " ${WHITE}Select SlowDNS Server Core:${NC}" >&2
  echo -e "   ${CYAN}1)${NC} Core Build Sendiri ${GRAY}(Official DNSTT - amd64 & arm64)${NC}" >&2
  echo -e "   ${CYAN}2)${NC} ePro Dev Core      ${GRAY}(HTTP Custom TXT/NULL/ST/FT/RX/VX - amd64)${NC}" >&2
  echo -ne "   ${CYAN}Select core [1-2, Default: 1] : ${NC}" >&2
  local c_opt
  read -r c_opt
  case "$c_opt" in
    2|epro|ePro) echo "epro" ;;
    *)           echo "dnstt" ;;
  esac
}

# Shared helper to install a SHA-256-verified prebuilt archive into $SLOWDNS_BIN
_slowdns_fetch_verified_archive() {
  local arc_name="$1"
  local sha_name="$2"
  local bin_inside="$3"
  local label="$4"

  local pre_tmp
  pre_tmp="$(mktemp -d /tmp/slowdns-prebuilt.XXXXXX)"
  chmod 700 "$pre_tmp"

  local -a sources=(
    "/usr/local/share/autoscript/bin/${arc_name}|/usr/local/share/autoscript/bin/${sha_name}"
    "https://github.com/risqinf/autoscript/releases/latest/download/${arc_name}|https://github.com/risqinf/autoscript/releases/latest/download/${sha_name}"
    "https://raw.githubusercontent.com/risqinf/autoscript/main/bin/${arc_name}|https://raw.githubusercontent.com/risqinf/autoscript/main/bin/${sha_name}"
  )

  local installed=0
  local pair s_arc s_sha exp_h act_h
  for pair in "${sources[@]}"; do
    s_arc="${pair%%|*}"
    s_sha="${pair#*|}"
    rm -f "${pre_tmp}/${arc_name}" "${pre_tmp}/${sha_name}" "${pre_tmp}/extract"/* 2>/dev/null || true
    if [[ "$s_arc" == http* ]]; then
      info "Downloading ${label} (${arc_name})..."
      curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 10 --max-time 60 \
        -o "${pre_tmp}/${arc_name}" "$s_arc" 2>/dev/null || continue
      curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 10 --max-time 30 \
        -o "${pre_tmp}/${sha_name}" "$s_sha" 2>/dev/null || continue
    else
      [[ -s "$s_arc" && -s "$s_sha" ]] || continue
      cp -f "$s_arc" "${pre_tmp}/${arc_name}"
      cp -f "$s_sha" "${pre_tmp}/${sha_name}"
    fi

    exp_h=$(awk '{print $1; exit}' "${pre_tmp}/${sha_name}" | tr -d '[:space:]')
    act_h=$(sha256sum "${pre_tmp}/${arc_name}" | awk '{print $1}')
    if [[ -n "$exp_h" && "$exp_h" == "$act_h" ]]; then
      mkdir -p "${pre_tmp}/extract"
      if tar -xzf "${pre_tmp}/${arc_name}" -C "${pre_tmp}/extract" 2>/dev/null && \
         (cd "${pre_tmp}/extract" && [[ -s SHA256SUMS ]] && sha256sum -c SHA256SUMS >/dev/null 2>&1) && \
         [[ -f "${pre_tmp}/extract/${bin_inside}" ]]; then
        install -m 0755 "${pre_tmp}/extract/${bin_inside}" "$SLOWDNS_BIN"
        ok "${label} SHA-256 verified & installed."
        installed=1
        break
      fi
    fi
  done

  rm -rf "$pre_tmp"
  [[ "$installed" -eq 1 ]]
}

# Install binary for the requested core ("epro" or "dnstt")
slowdns_install_core_binary() {
  local core="$1"
  local arch_label=""
  case "$(uname -m)" in
    x86_64|amd64)  arch_label="linux-amd64" ;;
    aarch64|arm64) arch_label="linux-arm64" ;;
  esac

  if [[ "$core" == "epro" ]]; then
    if [[ "$arch_label" != "linux-amd64" ]]; then
      err "ePro Dev prebuilt SlowDNS core only supports x86_64 (linux-amd64). Current arch: $(uname -m)."
      return 1
    fi
    _slowdns_fetch_verified_archive \
      "slowdns-epro-linux-amd64.tar.gz" \
      "slowdns-epro-linux-amd64.sha256" \
      "slowdns" \
      "SlowDNS ePro Dev Core" || {
        err "Failed to install SlowDNS ePro Dev Core."
        return 1
      }
    echo "epro" > "$SLOWDNS_CORE_FILE"
    chmod 644 "$SLOWDNS_CORE_FILE"
    ln -sf "$SLOWDNS_BIN" /usr/sbin/dns-server 2>/dev/null || true
    return 0
  fi

  # Core Build Sendiri (Official DNSTT): prebuilt verified archive first, source build fallback
  local dnstt_ok=0
  if [[ -n "$arch_label" ]]; then
    if _slowdns_fetch_verified_archive \
         "dnstt-server-${arch_label}.tar.gz" \
         "dnstt-server-${arch_label}.sha256" \
         "dnstt-server" \
         "Core Build Sendiri (dnstt-server ${arch_label})"; then
      dnstt_ok=1
    fi
  fi

  if [[ "$dnstt_ok" -eq 0 ]]; then
    if ! command -v go &>/dev/null || ! command -v git &>/dev/null; then
      info "Installing Go compiler & Git from Enterprise Linux repository..."
      dnf install -y golang git >/dev/null 2>&1 || true
    fi
    if ! command -v go &>/dev/null; then
      err "Go compiler unavailable. Install golang first: dnf install -y golang"
      return 1
    fi

    info "Compiling dnstt-server cleanly from official source (${SLOWDNS_GIT_URL})..."
    local build_tmp
    build_tmp=$(mktemp -d)
    chmod 700 "$build_tmp"
    if git clone --depth 1 "$SLOWDNS_GIT_URL" "$build_tmp/dnstt" >/dev/null 2>&1 || \
       git clone --depth 1 "https://github.com/Mygod/dnstt.git" "$build_tmp/dnstt" >/dev/null 2>&1; then
      (
        cd "$build_tmp/dnstt/dnstt-server" && \
        CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o "$SLOWDNS_BIN"
      )
      chmod 755 "$SLOWDNS_BIN" 2>/dev/null || true
      [[ -x "$SLOWDNS_BIN" ]] && dnstt_ok=1
    fi
    rm -rf "$build_tmp"
  fi

  if [[ "$dnstt_ok" -eq 0 || ! -x "$SLOWDNS_BIN" ]]; then
    err "Failed to build dnstt-server from official source. Check internet access."
    return 1
  fi

  echo "dnstt" > "$SLOWDNS_CORE_FILE"
  chmod 644 "$SLOWDNS_CORE_FILE"
  ln -sf "$SLOWDNS_BIN" /usr/sbin/dns-server 2>/dev/null || true
  ok "Core Build Sendiri (dnstt-server) ready."
}

# Install SlowDNS core
slowdns_install() {
  local req_core="${1:-}"
  ui_header "SLOWDNS (DNSTT) INSTALLATION"
  info "Preparing SlowDNS Server..."

  mkdir -p "$SLOWDNS_DIR"
  chmod 700 "$SLOWDNS_DIR"

  local chosen_core
  chosen_core=$(slowdns_prompt_core "$req_core")
  info "Selected core: ${chosen_core}"

  slowdns_install_core_binary "$chosen_core" || return 1

  # 2. Key generation
  if [[ ! -s "$SLOWDNS_KEY" || ! -s "$SLOWDNS_PUB" ]]; then
    slowdns_gen_keys || return 1
  fi

  # 3. Nameserver prompt
  local domain; domain=$(get_domain)
  local default_ns="ns.${domain}"
  local ns_input=""

  echo ""
  echo -e " ${WHITE}Enter your Nameserver (NS) Subdomain.${NC}"
  echo -e " ${YELLOW}Note: Make sure NS record points to an A record of this VPS IP.${NC}"
  echo -ne "   ${CYAN}Input Nameserver [Default: ${default_ns}] : ${NC}"
  read -r ns_input
  [[ -z "$ns_input" ]] && ns_input="$default_ns"

  # Clean input
  ns_input=$(echo "$ns_input" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
  if [[ ! "$ns_input" =~ ^[a-z0-9.-]+$ ]]; then
    err "Invalid domain name format."
    return 1
  fi

  echo "$ns_input" > "$SLOWDNS_NS"
  ok "Nameserver set to: ${ns_input}"

  # 4. Service setup & startup
  slowdns_setup_service || return 1
  slowdns_apply_firewall
  systemctl restart slowdns

  if svc_active slowdns; then
    ok "SlowDNS (DNSTT) Server installed and started successfully!"
  else
    warn "SlowDNS service failed to start. Check: journalctl -u slowdns"
  fi
}

# Uninstall SlowDNS
slowdns_uninstall() {
  ui_header "UNINSTALL SLOWDNS"
  echo -ne "   ${YELLOW}Input confirmation to remove SlowDNS? [y/N] : ${NC}"
  read -r confirm
  if [[ ! "$confirm" =~ ^[yY]$ ]]; then
    warn "Cancelled."
    return 0
  fi

  info "Stopping and removing SlowDNS service..."
  systemctl stop slowdns >/dev/null 2>&1
  systemctl disable slowdns >/dev/null 2>&1
  rm -f "$SLOWDNS_SERVICE"
  systemctl daemon-reload

  slowdns_remove_firewall

  rm -rf "$SLOWDNS_DIR"
  rm -f "$SLOWDNS_BIN" /usr/sbin/dns-server

  ok "SlowDNS (DNSTT) uninstalled completely."
}

# Start service
slowdns_start() {
  if ! slowdns_is_installed; then
    warn "SlowDNS is not installed yet. Please install it first."
    return 1
  fi
  slowdns_apply_firewall
  systemctl start slowdns
  if svc_active slowdns; then
    ok "SlowDNS service started."
  else
    err "Failed to start SlowDNS. Check journalctl -u slowdns."
  fi
}

# Stop service
slowdns_stop() {
  systemctl stop slowdns
  slowdns_remove_firewall
  ok "SlowDNS service stopped."
}

# Restart service
slowdns_restart() {
  if ! slowdns_is_installed; then
    warn "SlowDNS is not installed yet."
    return 1
  fi
  slowdns_apply_firewall
  systemctl restart slowdns
  if svc_active slowdns; then
    ok "SlowDNS service restarted."
  else
    err "Failed to restart SlowDNS."
  fi
}

# Change Nameserver
slowdns_change_ns() {
  if [[ ! -f "$SLOWDNS_NS" ]]; then
    warn "SlowDNS is not installed yet."
    return 1
  fi

  local current_ns; current_ns=$(cat "$SLOWDNS_NS" 2>/dev/null)
  local domain; domain=$(get_domain)
  local default_ns="ns.${domain}"

  ui_header "CHANGE SLOWDNS NAMESERVER"
  echo -e " Current NS : ${CYAN}${current_ns}${NC}"
  echo ""
  echo -ne "   ${CYAN}Input New Nameserver [Default: ${default_ns}] : ${NC}"
  read -r new_ns
  [[ -z "$new_ns" ]] && new_ns="$default_ns"
  new_ns=$(echo "$new_ns" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')

  if [[ ! "$new_ns" =~ ^[a-z0-9.-]+$ ]]; then
    err "Invalid domain name format."
    return 1
  fi

  echo "$new_ns" > "$SLOWDNS_NS"
  slowdns_setup_service
  systemctl restart slowdns
  ok "Nameserver changed to ${new_ns} and service reloaded."
}

# Regenerate keypair
slowdns_regen_key() {
  if [[ ! -x "$SLOWDNS_BIN" ]]; then
    warn "SlowDNS is not installed yet."
    return 1
  fi

  ui_header "REGENERATE SLOWDNS KEYPAIR"
  echo -ne "   ${YELLOW}Input confirmation to regenerate keypair? [y/N] : ${NC}"
  read -r confirm
  if [[ ! "$confirm" =~ ^[yY]$ ]]; then
    warn "Cancelled."
    return 0
  fi

  slowdns_gen_keys || return 1
  slowdns_setup_service
  systemctl restart slowdns
  ok "New keypair active."
  echo -e " Public Key : ${GREEN}$(cat "$SLOWDNS_PUB" 2>/dev/null)${NC}"
}

# Switch SlowDNS core cleanly while preserving keys & nameserver
slowdns_switch_core() {
  if [[ ! -f "$SLOWDNS_NS" || ! -f "$SLOWDNS_KEY" ]]; then
    warn "SlowDNS is not installed yet. Running full installation..."
    slowdns_install "${1:-}"
    return $?
  fi

  ui_header "SWITCH SLOWDNS CORE"
  echo -e " Active Core : ${CYAN}$(slowdns_core_label)${NC}"
  local chosen_core
  chosen_core=$(slowdns_prompt_core "${1:-}")

  systemctl stop slowdns >/dev/null 2>&1 || true
  if ! slowdns_install_core_binary "$chosen_core"; then
    systemctl start slowdns >/dev/null 2>&1 || true
    return 1
  fi
  slowdns_setup_service || return 1
  slowdns_apply_firewall
  systemctl restart slowdns
  if svc_active slowdns; then
    ok "Switched SlowDNS core to: $(slowdns_core_label)"
  else
    warn "Core switched, but slowdns service failed to start. Check: journalctl -u slowdns"
  fi
}

# Display detailed info
slowdns_info() {
  local status_badge; status_badge=$(svc_badge slowdns)
  local ns; ns=$(cat "$SLOWDNS_NS" 2>/dev/null || echo "(not set)")
  local pub; pub=$(cat "$SLOWDNS_PUB" 2>/dev/null || echo "(not generated)")
  local core_lbl; core_lbl=$(slowdns_core_label)

  ui_header "SLOWDNS (DNSTT) INFORMATION"
  ui_status "Service " "$status_badge"
  ui_kv "Core" "${core_lbl}"
  ui_kv "Port" "53 / 5300 UDP"
  ui_kv "Forward" "Dropbear SSH (127.0.0.1:109)"
  ui_kv "Nameserver" "${ns}"
  ui_kv "Public Key" "${pub}"
  ui_rule
}

# CLI dispatcher
case "${1:-}" in
  install)     slowdns_install "${2:-}" ;;
  switch-core|core) slowdns_switch_core "${2:-}" ;;
  uninstall)   slowdns_uninstall ;;
  start)     slowdns_start ;;
  stop)      slowdns_stop ;;
  restart)   slowdns_restart ;;
  change-ns) slowdns_change_ns ;;
  regen-key) slowdns_regen_key ;;
  info)      slowdns_info ;;
  status)    svc_badge slowdns ;;
  *)
    if command -v menu-slowdns &>/dev/null; then
      menu-slowdns
    elif [[ -f /usr/local/sbin/menu/menu-slowdns.sh ]]; then
      /usr/local/sbin/menu/menu-slowdns.sh
    elif [[ -f "$(dirname "$0")/../menu/menu-slowdns.sh" ]]; then
      "$(dirname "$0")/../menu/menu-slowdns.sh"
    elif [[ -f "$(dirname "$0")/menu-slowdns.sh" ]]; then
      "$(dirname "$0")/menu-slowdns.sh"
    else
      slowdns_info
    fi
    ;;
esac
