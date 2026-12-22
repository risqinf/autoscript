#!/usr/bin/env bash
# ========================================================
# Project: Autoscript VPN by risqinf
# Description: UDP Request (SocksIP) Manager Submenu
# License: Apache License 2.0 (see LICENSE file)
# Repository: https://github.com/risqinf/autoscript
# ========================================================
[[ -f /usr/local/sbin/lib/common.sh ]] && . /usr/local/sbin/lib/common.sh || . "$(dirname "$0")/../lib/common.sh"

require_root

menu_udp_request() {
  clear
  ui_header "UDP REQUEST (SOCKSIP) MANAGER"

  local status_badge="OFF"
  if svc_active udp-request; then
    status_badge="${GREEN}ON${NC}"
  fi
  local installed="no"
  [[ -x /usr/local/bin/udp-request ]] && installed="yes"
  local exclude="53,5300,5301,5302,5303,443,8443,1194,2200,7100,7200,7300,51820"
  [[ -s /etc/udp-request/exclude ]] && exclude=$(cat /etc/udp-request/exclude | tr -d '[:space:]')

  ui_status "UDP Request Status" "$status_badge"
  ui_kv "Installed" "$installed"
  ui_kv "Port" "36712/udp"
  ui_kv "Auth Mode" "system (PAM - SSH accounts)"
  ui_kv "Exclude" "$exclude"
  ui_kv "Default" "OFF after install"
  ui_rule

  ui_opt 1 "Install Engine (binary only, service stays OFF)"
  ui_opt 2 "Enable / Start UDP Request"
  ui_opt 3 "Disable / Stop UDP Request"
  ui_opt 4 "Restart UDP Request"
  ui_opt 5 "Set Excluded UDP Ports"
  ui_opt 6 "Uninstall UDP Request"
  ui_rule
  ui_opt 0 "Back to SSH Menu"
  ui_foot

  echo -ne "   ${CYAN}Select menu [0-6] : ${NC}"
  read -r opt
  case "$opt" in
    1)
      clear
      udp-request install
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
      ;;
    2)
      clear
      udp-request enable
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
      ;;
    3)
      clear
      udp-request disable
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
      ;;
    4)
      clear
      udp-request restart
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
      ;;
    5)
      clear
      udp-request exclude
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
      ;;
    6)
      clear
      udp-request uninstall
      echo ""
      read -rp " Press Enter to continue..."
      menu_udp_request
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
      echo -e "   ${RED}[!] Invalid option. Please select [0-6].${NC}"
      sleep 1
      menu_udp_request
      ;;
  esac
}

menu_udp_request
