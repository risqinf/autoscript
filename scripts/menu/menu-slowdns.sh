#!/usr/bin/env bash
# ========================================================
# Project: Autoscript VPN by risqinf
# Description: SlowDNS (DNSTT) Manager Submenu
# License: Apache License 2.0 (see LICENSE file)
# Repository: https://github.com/risqinf/autoscript
# ========================================================
[[ -f /usr/local/sbin/lib/common.sh ]] && . /usr/local/sbin/lib/common.sh || . "$(dirname "$0")/../lib/common.sh"

require_root

menu_slowdns() {
  clear
  ui_header "SLOWDNS (DNSTT) MANAGER"

  local status_badge; status_badge=$(svc_badge slowdns)
  local ns; ns=$(cat /etc/slowdns/nameserver 2>/dev/null)
  [[ -z "$ns" ]] && ns="${YELLOW}(not configured)${NC}"

  local pub; pub=$(cat /etc/slowdns/server.pub 2>/dev/null)
  [[ -z "$pub" ]] && pub="${YELLOW}(not generated)${NC}"

  local core_id; core_id=$(cat /etc/slowdns/core 2>/dev/null | tr -d '[:space:]')
  local core_disp="Core Build Sendiri (Official DNSTT)"
  [[ "$core_id" == "epro" ]] && core_disp="ePro Dev Core (HTTP Custom)"

  ui_status "SlowDNS Status" "$status_badge"
  ui_kv "Active Core" "$core_disp"
  ui_kv "Nameserver" "$ns"
  ui_kv "Public Key" "$pub"
  ui_kv "Port" "53 / 5300 UDP"
  ui_kv "Target" "Dropbear SSH (127.0.0.1:109)"
  if [[ -f /etc/slowdns/xray/demux.json ]]; then
    ui_rule
    ui_kv "Xray DNSTT" "ON (VLESS/VMESS/Trojan)"
    for proto in vless vmess trojan; do
      local xns
      xns=$(cat "/etc/slowdns/xray/${proto}.ns" 2>/dev/null)
      ui_kv "Xray ${proto^^}" "${xns:-unset}"
    done
  fi
  ui_rule

  ui_opt 1 "Start / Restart SlowDNS"
  ui_opt 2 "Stop SlowDNS"
  ui_opt 3 "Change Nameserver"
  ui_opt 4 "Regenerate Keypair"
  ui_opt 5 "Switch SlowDNS Core (ePro Dev / Build Sendiri)"
  ui_opt 6 "Install / Reinstall SlowDNS"
  ui_opt 7 "Uninstall SlowDNS"
  ui_opt 8 "Enable / Configure Xray DNSTT (VLESS/VMESS/Trojan)"
  ui_opt 9 "Disable Xray DNSTT Bridges"
  ui_opt 10 "Xray DNSTT Information"
  ui_rule
  ui_opt 0 "Back to SSH Menu"
  ui_foot

  echo -ne "   ${CYAN}Select menu [0-10] : ${NC}"
  read -r opt
  case "$opt" in
    1)
      clear
      slowdns start || slowdns restart
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    2)
      clear
      slowdns stop
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    3)
      clear
      slowdns change-ns
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    4)
      clear
      slowdns regen-key
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    5)
      clear
      slowdns switch-core
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    6)
      clear
      slowdns install
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    7)
      clear
      slowdns uninstall
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    8)
      clear
      slowdns xray-enable
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    9)
      clear
      slowdns xray-disable
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    10)
      clear
      slowdns xray-info
      echo ""
      read -rp " Press Enter to continue..."
      menu_slowdns
      ;;
    0|x|X)
      if command -v menu-ssh &>/dev/null; then
        menu-ssh
      elif [[ -f /usr/local/sbin/menu/menu-ssh.sh ]]; then
        /usr/local/sbin/menu/menu-ssh.sh
      elif [[ -f "$(dirname "$0")/menu-ssh.sh" ]]; then
        "$(dirname "$0")/menu-ssh.sh"
      else
        menu
      fi
      ;;
    *)
      echo -e "   ${RED}[!] Invalid option. Please select [0-10].${NC}"
      sleep 1
      menu_slowdns
      ;;
  esac
}

menu_slowdns
