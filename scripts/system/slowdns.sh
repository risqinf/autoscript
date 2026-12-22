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

# --- Xray DNSTT bridge (SlowDNS for VLESS/VMESS/Trojan accounts) ---
# Each protocol gets its own dnstt-server instance on a loopback UDP port with
# its own NS subdomain, and a QNAME demuxer on :53 that routes queries by
# suffix. The :53 router replaces the legacy 53 -> 5300 iptables redirect.
SLOWDNS_DEMUX_BIN="/usr/local/sbin/dnstt-demux.py"
SLOWDNS_DEMUX_SERVICE="/etc/systemd/system/dnstt-demux.service"
SLOWDNS_XRAY_DIR="${SLOWDNS_DIR}/xray"
SLOWDNS_DEMUX_CONF="${SLOWDNS_XRAY_DIR}/demux.json"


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
# When the Xray DNSTT QNAME demuxer is installed it owns :53, so the legacy
# 53 -> 5300 redirect must stay OFF (otherwise the router never sees traffic).
slowdns_apply_firewall() {
  local demux_installed=0
  slowdns_xray_is_installed && demux_installed=1

  if command -v firewall-cmd &>/dev/null && svc_active firewalld; then
    firewall-cmd --add-port=53/udp --permanent >/dev/null 2>&1 || true
    firewall-cmd --add-port=5300/udp --permanent >/dev/null 2>&1 || true
    if [[ "$demux_installed" -eq 0 ]]; then
      firewall-cmd --add-forward-port=port=53:proto=udp:toport=5300 --permanent >/dev/null 2>&1 || true
    else
      firewall-cmd --remove-forward-port=port=53:proto=udp:toport=5300 --permanent >/dev/null 2>&1 || true
    fi
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi

  # Fallback / redundant direct iptables rules
  if command -v iptables &>/dev/null; then
    if ! iptables -C INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null; then
      iptables -I INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null || true
    fi
    if [[ "$demux_installed" -eq 0 ]]; then
      if ! iptables -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null; then
        iptables -t nat -I PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null || true
      fi
    else
      while iptables -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null; do
        iptables -t nat -D PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null || break
      done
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

  # Also remove the Xray DNSTT bridges if they were deployed.
  if slowdns_xray_is_installed; then
    systemctl stop dnstt-demux slowdns-vless slowdns-vmess slowdns-trojan >/dev/null 2>&1
    systemctl disable dnstt-demux slowdns-vless slowdns-vmess slowdns-trojan >/dev/null 2>&1
    rm -f "$SLOWDNS_DEMUX_SERVICE" \
          /etc/systemd/system/slowdns-vless.service \
          /etc/systemd/system/slowdns-vmess.service \
          /etc/systemd/system/slowdns-trojan.service
  fi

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
  if slowdns_xray_is_installed; then
    ui_rule
    for proto in vless vmess trojan; do
      local xns
      xns=$(slowdns_xray_ns "$proto")
      ui_kv "Xray ${proto^^}" "${xns:-unset} -> :$(slowdns_xray_port "$proto") UDP"
    done
  fi
  ui_rule
}

# --- XRAY DNSTT BRIDGE -------------------------------------------------------

slowdns_xray_port() {
  case "$1" in
    vless)  echo "5301" ;;
    vmess)  echo "5302" ;;
    trojan) echo "5303" ;;
  esac
}

slowdns_xray_target() {
  case "$1" in
    vless)  echo "127.0.0.1:10091" ;;
    vmess)  echo "127.0.0.1:10092" ;;
    trojan) echo "127.0.0.1:10093" ;;
  esac
}

slowdns_xray_ns_file() { echo "${SLOWDNS_XRAY_DIR}/${1}.ns"; }

slowdns_xray_ns() {
  local f; f=$(slowdns_xray_ns_file "$1")
  [[ -s "$f" ]] && cat "$f" | tr -d '[:space:]'
}

slowdns_xray_is_installed() {
  [[ -f "$SLOWDNS_DEMUX_CONF" && -f "$SLOWDNS_DEMUX_SERVICE" ]]
}

# Ensure the three raw-TCP Xray inbounds exist (idempotent, migration-safe).
# Clients are cloned from the -ws inbound so every existing account inherits.
slowdns_xray_ensure_inbounds() {
  if [[ ! -x /usr/local/bin/xray || ! -f "$AS_CONFIG" ]]; then
    err "Xray is not installed; cannot add DNSTT inbounds."
    return 1
  fi

  # shellcheck disable=SC2016
  if ! cfg_apply '
    def addin(tag; proto; port):
      if ([.inbounds[] | select(.tag == tag)] | length) == 0 then
        .inbounds += [{
          "tag": tag,
          "listen": "127.0.0.1",
          "port": port,
          "protocol": proto,
          "settings": (
            if proto == "vless" then
              {"decryption": "none", "clients": (([.inbounds[] | select(.tag == "vless-ws") | .settings.clients] | first) // [])}
            else
              {"clients": (([.inbounds[] | select(.tag == (proto + "-ws")) | .settings.clients] | first) // [])}
            end
          ),
          "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false}
        }]
      else . end
    ;
    . | addin("vless-dnstt"; "vless"; 10091) | addin("vmess-dnstt"; "vmess"; 10092) | addin("trojan-dnstt"; "trojan"; 10093)
  '; then
    err "Failed to add Xray DNSTT inbounds (see error above)."
    return 1
  fi
  return 0
}

# Write a per-protocol dnstt-server unit bound to loopback only.
slowdns_xray_setup_service() {
  local proto="$1"
  local ns
  ns=$(slowdns_xray_ns "$proto")
  if [[ -z "$ns" ]]; then
    err "Nameserver for ${proto^^} is not configured."
    return 1
  fi

  local port
  port=$(slowdns_xray_port "$proto")
  local target
  target=$(slowdns_xray_target "$proto")

  local exec_cmd
  if [[ "$(slowdns_get_core)" == "epro" ]]; then
    exec_cmd="${SLOWDNS_BIN} -udp 127.0.0.1:${port} -record-type auto -privkey-file ${SLOWDNS_KEY} ${ns} ${target}"
  else
    exec_cmd="${SLOWDNS_BIN} -udp 127.0.0.1:${port} -privkey-file ${SLOWDNS_KEY} ${ns} ${target}"
  fi

  cat > "/etc/systemd/system/slowdns-${proto}.service" <<EOF
[Unit]
Description=SlowDNS (DNSTT) Xray Bridge - ${proto^^}
After=network.target xray.service slowdns.service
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

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable "slowdns-${proto}" >/dev/null 2>&1
}

# Write the QNAME demuxer config + unit, then replace the legacy redirect.
slowdns_xray_setup_demux() {
  mkdir -p "$SLOWDNS_XRAY_DIR"

  local routes="[]"
  for proto in vless vmess trojan; do
    local ns
    ns=$(slowdns_xray_ns "$proto")
    [[ -z "$ns" ]] && continue
    local port
    port=$(slowdns_xray_port "$proto")
    routes=$(jq -nc --arg ns "$ns" --arg up "127.0.0.1:${port}" \
      '$routes + [{suffix: $ns, upstream: $up}]' --argjson routes "$routes")
  done

  local json
  json=$(jq -nc --arg listen "0.0.0.0:53" --arg def "127.0.0.1:5300" --argjson routes "$routes" \
    '{listen: $listen, default: $def, routes: $routes, idle_timeout: 300}')
  echo "$json" > "$SLOWDNS_DEMUX_CONF"
  chmod 600 "$SLOWDNS_DEMUX_CONF"

  cat > "$SLOWDNS_DEMUX_SERVICE" <<'EOF_DNSMUX'
[Unit]
Description=SlowDNS (DNSTT) QNAME Demuxer - :53 router
Documentation=https://github.com/risqinf/autoscript
After=network.target slowdns.service
StartLimitIntervalSec=0

[Service]
Type=simple
User=root
ExecStart=/usr/bin/python3 /usr/local/sbin/dnstt-demux.py --config /etc/slowdns/xray/demux.json
Restart=always
RestartSec=3s
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF_DNSMUX
  systemctl daemon-reload
  systemctl enable dnstt-demux >/dev/null 2>&1

  # The demuxer owns :53 — drop the legacy 53 -> 5300 redirect.
  slowdns_remove_firewall >/dev/null 2>&1 || true
}

# Install / reconfigure Xray DNSTT for VLESS, VMESS and Trojan accounts.
slowdns_xray_install() {
  if ! slowdns_is_installed; then
    err "SlowDNS is not installed yet. Run 'slowdns install' first."
    return 1
  fi

  ui_header "SLOWDNS (DNSTT) FOR XRAY ACCOUNTS"
  info "Adds VLESS / VMESS / Trojan DNSTT bridges (raw TCP loopback inbounds)."

  slowdns_xray_ensure_inbounds || return 1

  local base
  base=$(get_domain)
  [[ "$base" == "not set" || -z "$base" ]] && base="example.com"

  for proto in vless vmess trojan; do
    local defns="${proto}.${base}"
    local current
    current=$(slowdns_xray_ns "$proto")
    [[ -n "$current" ]] && defns="$current"

    echo -ne "   ${CYAN}Nameserver ${proto^^} [Default: ${defns}] : ${NC}"
    read -r input
    input=$(echo "${input:-$defns}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
    if [[ ! "$input" =~ ^[a-z0-9.-]+$ ]]; then
      err "Invalid nameserver format."
      return 1
    fi
    echo "$input" > "$(slowdns_xray_ns_file "$proto")"
  done

  slowdns_xray_setup_demux || return 1
  for proto in vless vmess trojan; do
    slowdns_xray_setup_service "$proto" || return 1
  done

  systemctl restart dnstt-demux
  for proto in vless vmess trojan; do
    systemctl restart "slowdns-${proto}"
  done

  if svc_active dnstt-demux; then
    ok "Xray DNSTT bridges installed and running (VLESS/VMESS/Trojan)."
  else
    warn "Demuxer failed to start. Check: journalctl -u dnstt-demux"
  fi
}

slowdns_xray_uninstall() {
  ui_header "UNINSTALL XRAY DNSTT BRIDGES"
  echo -ne "   ${YELLOW}Confirm to remove SlowDNS Xray bridges? [y/N] : ${NC}"
  read -r confirm
  if [[ ! "$confirm" =~ ^[yY]$ ]]; then
    warn "Cancelled."
    return 0
  fi

  systemctl stop dnstt-demux slowdns-vless slowdns-vmess slowdns-trojan >/dev/null 2>&1
  systemctl disable dnstt-demux slowdns-vless slowdns-vmess slowdns-trojan >/dev/null 2>&1
  rm -f "$SLOWDNS_DEMUX_SERVICE" \
        /etc/systemd/system/slowdns-vless.service \
        /etc/systemd/system/slowdns-vmess.service \
        /etc/systemd/system/slowdns-trojan.service
  systemctl daemon-reload
  rm -rf "$SLOWDNS_XRAY_DIR"

  # Restore the legacy 53 -> 5300 redirect for the SSH tunnel.
  slowdns_apply_firewall
  systemctl restart slowdns 2>/dev/null || true
  ok "Xray DNSTT bridges removed; legacy SlowDNS (SSH) routing restored."
}

slowdns_xray_info() {
  local enabled="no"
  slowdns_xray_is_installed && enabled="yes"

  ui_header "SLOWDNS (DNSTT) XRAY INFORMATION"
  ui_kv "Enabled" "$enabled"
  if slowdns_xray_is_installed; then
    local pub
    pub=$(cat "$SLOWDNS_PUB" 2>/dev/null || echo "(not generated)")
    for proto in vless vmess trojan; do
      local ns port target svc
      ns=$(slowdns_xray_ns "$proto")
      port=$(slowdns_xray_port "$proto")
      target=$(slowdns_xray_target "$proto")
      if svc_active "slowdns-${proto}"; then
        svc="${GREEN}active${NC}"
      else
        svc="${RED}inactive${NC}"
      fi
      ui_kv "${proto^^} NS" "${ns:-(unset)}"
      ui_kv "  ${proto^^} port" ":${port} UDP -> ${target} (${svc})"
    done
    ui_kv "Public Key" "$pub"
  fi
  ui_rule
}

# --- /XRAY DNSTT BRIDGE ------------------------------------------------------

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
  xray-enable)   slowdns_xray_install ;;
  xray-disable)  slowdns_xray_uninstall ;;
  xray-info)     slowdns_xray_info ;;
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
