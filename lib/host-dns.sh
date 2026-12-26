#!/bin/bash

hkz_host_dns_target() {
  if [ -L /etc/resolv.conf ] && systemctl is-active --quiet systemd-resolved &&
    [[ "$(readlink -f /etc/resolv.conf)" == /run/systemd/resolve/* ]]; then
    echo /etc/systemd/resolved.conf.d/hkz-dns.conf
  else
    echo /etc/resolv.conf
  fi
}

hkz_dns_replace() {
  local src="$1" dst="$2" tmp
  if [ "$src" = absent ]; then
    rm -f -- "$dst"
  else
    tmp=$(mktemp "${dst}.XXXXXX") || return 1
    cp -a --remove-destination "$src" "$tmp" && mv -Tf "$tmp" "$dst" || {
      rm -f "$tmp"
      return 1
    }
  fi
}

hkz_dns_reload() {
  if [ "$1" != /etc/resolv.conf ]; then
    systemctl restart systemd-resolved || return 1
  fi
}

hkz_dns_change() (
  local action="$1" target dir backup work previous=absent next
  shift
  target=$(hkz_host_dns_target)
  dir="$HKZ_STAMP_DIR/host-dns"
  backup="$dir/${target##*/}.original"
  mkdir -p "$dir" "$(dirname "$target")" || return 1
  exec 9>"$dir/lock" || return 1
  flock -n 9 || return 1
  work=$(mktemp -d "$dir/tmp.XXXXXXXX") || return 1
  trap 'rm -rf -- "$work"' EXIT
  if [ -e "$target" ] || [ -L "$target" ]; then
    previous="$work/previous"
    cp -a "$target" "$previous" || return 1
  fi
  if [ "$action" = restore ]; then
    if [ -e "$backup" ] || [ -L "$backup" ]; then
      next="$backup"
    elif [ "$target" != /etc/resolv.conf ] && [ "$previous" != absent ]; then
      next=absent
    else
      msg_warn "$(hkz_t dns_missing)"
      return 1
    fi
  else
    python3 -c 'import ipaddress,sys
ips=sys.argv[1:]
if not 1<=len(ips)<=3: sys.exit(1)
for value in ips:
    addr=ipaddress.ip_address(value)
    if "%" in value or addr.is_multicast or addr.is_unspecified: sys.exit(1)' "$@" 2>/dev/null || {
      msg_err "$(hkz_t dns_invalid)"
      return 1
    }
    if [ "$target" = /etc/resolv.conf ] && [ ! -e "$backup" ] && [ ! -L "$backup" ]; then
      [ "$previous" != absent ] || return 1
      hkz_dns_replace "$previous" "$backup" || return 1
    fi
    next="$work/new"
    if [ "$target" = /etc/resolv.conf ]; then
      printf 'nameserver %s\n' "$@" >"$next" || return 1
    else
      printf '[Resolve]\nDNS=\nDNS=%s\nFallbackDNS=\nDomains=~.\n' "$*" >"$next" || return 1
    fi
    chmod 644 "$next" || return 1
  fi
  hkz_dns_replace "$next" "$target" || return 1
  if ! hkz_dns_reload "$target" || ! timeout 12 getent ahosts github.com >/dev/null; then
    hkz_dns_replace "$previous" "$target" && hkz_dns_reload "$target" || return 1
    msg_warn "$(hkz_t dns_rollback)"
    return 1
  fi
  if [ "$action" = restore ]; then
    rm -f "$backup"
    msg_ok "$(hkz_t dns_ok)"
  else
    msg_ok "$(hkz_t host_dns_set) $*"
  fi
)

hkz_host_apply_dns() {
  local -a servers
  read -ra servers <<<"$(hkz_dns_servers)"
  hkz_dns_change set "${servers[@]}"
}

hkz_host_dns_menu() {
  [[ $EUID -eq 0 ]] || { msg_err "$(hkz_t err_root)"; return 1; }
  local choice
  local -a servers
  while true; do
    print_rule
    echo "  $(hkz_t dns_host)"
    if [ "$(hkz_host_dns_target)" != /etc/resolv.conf ]; then
      resolvectl dns || true
    else
      awk '$1=="nameserver" { print "  " $2 }' /etc/resolv.conf || true
    fi
    echo "  [1] $(hkz_dns_servers)"
    echo "  [2] $(hkz_t dns_custom)"
    echo "  [3] $(hkz_t dns_restore)"
    echo "  [0] $(hkz_t hakyz_dns_back)"
    printf '  %s: ' "$(hkz_t menu_choice)"
    read -r choice || return 0
    case "$choice" in
      1) hkz_host_apply_dns || msg_warn "$(hkz_t dns_error)" ;;
      2)
        printf '  %s: ' "$(hkz_t dns_input)"
        read -ra servers || return 0
        hkz_dns_change set "${servers[@]}" || msg_warn "$(hkz_t dns_error)"
        ;;
      3) hkz_dns_change restore || msg_warn "$(hkz_t dns_error)" ;;
      0|"") return 0 ;;
      *) msg_err "$(hkz_t menu_invalid)" ;;
    esac
  done
}
