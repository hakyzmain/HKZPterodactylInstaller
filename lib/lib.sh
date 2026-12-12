#!/bin/bash

set -e

export INSTALLER_NAME="HKZPterodactylInstaller"
export HKZ_INSTALLER_REPO="${HKZ_INSTALLER_REPO:-hakyzmain/HKZPterodactylInstaller}"
export HKZ_INSTALLER_BRANCH="${HKZ_INSTALLER_BRANCH:-main}"
export HKZ_OPT_DIR="${HKZ_OPT_DIR:-/opt/HKZPterodactylInstaller}"
export HKZ_LEGACY_OPT_DIRS="/opt/phkz /opt/HKZPanelAutoInstaller"
export HKZ_INSTALL_DIR="${HKZ_INSTALL_DIR:-}"
export HKZ_INSTALLER_RAW="${HKZ_INSTALLER_RAW:-https://raw.githubusercontent.com/${HKZ_INSTALLER_REPO}/${HKZ_INSTALLER_BRANCH}/install.sh}"
export HKZ_SHORT_RAW="${HKZ_SHORT_RAW:-https://raw.githubusercontent.com/${HKZ_INSTALLER_REPO}/${HKZ_INSTALLER_BRANCH}/run.sh}"
export HKZ_INSTALLER_REV="${HKZ_INSTALLER_REV:-144}"
export HKZ_STAMP_DIR="/var/lib/phkz"
export HKZ_STAMP_THEME="${HKZ_STAMP_DIR}/hkz-aurora-theme"
export HKZ_STAMP_PANEL="${HKZ_STAMP_DIR}/panel"
export HKZ_STAMP_WINGS="${HKZ_STAMP_DIR}/wings"
export WINGS_DL_BASE_URL="https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_"

_LIB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "${_LIB_ROOT}/VERSION" ]; then
  INSTALLER_VERSION=$(tr -d '[:space:]' <"${_LIB_ROOT}/VERSION")
else
  INSTALLER_VERSION="${INSTALLER_VERSION:-1.4.0}"
fi
export INSTALLER_VERSION
export PANEL_DIR="${PANEL_DIR:-/var/www/pterodactyl}"
export PANEL_DL_URL="https://github.com/pterodactyl/panel/releases/latest/download/panel.tar.gz"
export LOG_PATH="/var/log/HKZPterodactylInstaller.log"

export C_RESET='\033[0m'
export C_BOLD='\033[1m'
export C_DIM='\033[2m'
export C_PURPLE='\033[0;35m'
export C_CYAN='\033[0;36m'
export C_BLUE='\033[0;34m'
export C_GREEN='\033[0;32m'
export C_YELLOW='\033[1;33m'
export C_RED='\033[0;31m'

email_regex="^(([A-Za-z0-9]+((\.|\-|\_|\+)?[A-Za-z0-9]?)*[A-Za-z0-9]+)|[A-Za-z0-9]+)@(([A-Za-z0-9]+)+((\.|\-|\_)?([A-Za-z0-9]+)+)*)+\.([A-Za-z]{2,})+$"
password_charset='A-Za-z0-9!"#%&()*+,-./:;<=>?@[\]^_`{|}~'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"

lib_loaded() { return 0; }

hkz_init_install_dir() {
  local leg
  if [ -n "${HKZ_INSTALL_DIR:-}" ]; then
    return 0
  fi
  if [ -d "$HKZ_OPT_DIR" ]; then
    export HKZ_INSTALL_DIR="$HKZ_OPT_DIR"
    return 0
  fi
  for leg in $HKZ_LEGACY_OPT_DIRS; do
    if [ -d "$leg" ]; then
      export HKZ_INSTALL_DIR="$leg"
      return 0
    fi
  done
  export HKZ_INSTALL_DIR="$HKZ_OPT_DIR"
}

hkz_migrate_install_paths() {
  local leg
  rm -rf /opt/PterodactylHKZAutoInstaller 2>/dev/null || true
  for leg in $HKZ_LEGACY_OPT_DIRS; do
    if [ -d "$leg" ] && [ ! -e "$HKZ_OPT_DIR" ]; then
      ln -sfn "$leg" "$HKZ_OPT_DIR" 2>/dev/null || true
      break
    fi
  done
  for f in /var/log/phkz.log /var/log/HKZPanelAutoInstaller.log; do
    if [ -f "$f" ] && [ ! -f "$LOG_PATH" ]; then
      ln -sfn "$f" "$LOG_PATH" 2>/dev/null || true
      break
    fi
  done
}

hkz_init_install_dir
hkz_migrate_install_paths

resolve_github_token() {
  GITHUB_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  [ -z "$GITHUB_TOKEN" ] && [ -f /root/.phkz_github_token ] && GITHUB_TOKEN=$(tr -d '[:space:]' </root/.phkz_github_token)
  [ -z "$GITHUB_TOKEN" ] && command -v gh >/dev/null 2>&1 && GITHUB_TOKEN=$(gh auth token 2>/dev/null || true)
  export GITHUB_TOKEN
}

hkz_fix_script() {
  local f="$1"
  [ -f "$f" ] && sed -i 's/\r$//' "$f" 2>/dev/null || sed -i '' 's/\r$//' "$f" 2>/dev/null || true
}

hkz_mark_panel() { mkdir -p "$HKZ_STAMP_DIR"; date -Iseconds >"$HKZ_STAMP_PANEL"; }
hkz_mark_wings() { mkdir -p "$HKZ_STAMP_DIR"; date -Iseconds >"$HKZ_STAMP_WINGS"; }

hkz_panel_dir_from_nginx() {
  local f root d
  for f in \
    /etc/nginx/sites-enabled/pterodactyl.conf \
    /etc/nginx/sites-available/pterodactyl.conf \
    /etc/nginx/conf.d/pterodactyl.conf \
    /etc/nginx/sites-enabled/*pterodactyl* \
    /etc/nginx/sites-available/*pterodactyl* \
    /etc/nginx/sites-enabled/panel.conf \
    /etc/nginx/sites-available/panel.conf \
    /etc/nginx/conf.d/panel.conf \
    /etc/nginx/sites-enabled/*panel* \
    /etc/nginx/sites-available/*panel*; do
    [ -f "$f" ] || continue
    root=$(grep -E '^\s*root\s+' "$f" 2>/dev/null | head -1 | awk '{print $2}' | tr -d ';"')
    [ -z "$root" ] && continue
    d="${root%/public}"
    [ -f "${d}/artisan" ] && { echo "$(cd "$d" && pwd)"; return 0; }
    [ -f "${root}/../artisan" ] && { echo "$(cd "$(dirname "$root")" && pwd)"; return 0; }
  done
  return 1
}

hkz_resolve_panel_dir() {
  local try found
  if [ -f "${PANEL_DIR}/artisan" ]; then
    PANEL_DIR="$(cd "$PANEL_DIR" && pwd)"
    export PANEL_DIR
    return 0
  fi
  for try in \
    /var/www/pterodactyl \
    /var/www/panel \
    /var/www/html/pterodactyl \
    /var/www/html/panel \
    /srv/pterodactyl \
    /srv/panel \
    /opt/pterodactyl \
    /opt/panel \
    /var/www/Pterodactyl; do
    if [ -f "${try}/artisan" ]; then
      PANEL_DIR="$(cd "$try" && pwd)"
      export PANEL_DIR
      return 0
    fi
  done
  found=$(find /var/www /srv /opt -maxdepth 3 -type f -name artisan 2>/dev/null | head -20)
  for try in $found; do
    try=$(dirname "$try")
    if hkz_is_pterodactyl_panel "$try" 2>/dev/null || [ -f "${try}/app/Models/Server.php" ]; then
      PANEL_DIR="$(cd "$try" && pwd)"
      export PANEL_DIR
      return 0
    fi
  done
  found=$(hkz_panel_dir_from_nginx) || true
  if [ -n "$found" ] && [ -f "${found}/artisan" ]; then
    PANEL_DIR="$found"
    export PANEL_DIR
    return 0
  fi
  return 1
}

hkz_is_pterodactyl_panel() {
  local d="${1:-$PANEL_DIR}"
  [ -f "${d}/artisan" ] || return 1
  grep -q 'Pterodactyl\\Panel' "${d}/artisan" 2>/dev/null && return 0
  [ -f "${d}/composer.json" ] && grep -qi 'pterodactyl/panel' "${d}/composer.json" 2>/dev/null && return 0
  [ -f "${d}/app/Models/User.php" ] && return 0
  return 1
}

hkz_panel_installed_by_us() {
  [ -f "$HKZ_STAMP_PANEL" ]
}

hkz_wings_installed_by_us() {
  [ -f "$HKZ_STAMP_WINGS" ]
}

hkz_panel_external_install() {
  hkz_resolve_panel_dir 2>/dev/null || true
  [ -f "${PANEL_DIR}/artisan" ] && ! hkz_panel_installed_by_us
}

hkz_panel_core_ok() {
  local d="${1:-$PANEL_DIR}"
  [ -f "${d}/artisan" ] || return 1
  [ -f "${d}/public/index.php" ] || return 1
  [ -f "${d}/resources/views/layouts/admin.blade.php" ] || return 1
  [ -d "${d}/app" ] || return 1
  [ -d "${d}/resources/views" ] || return 1
}

hkz_panel_files_exist() {
  hkz_resolve_panel_dir 2>/dev/null || true
  hkz_is_pterodactyl_panel && return 0
  [ -f "${PANEL_DIR}/artisan" ] && return 0
  return 1
}

hkz_ensure_wings_etc() {
  mkdir -p /etc/pterodactyl /var/run/wings /var/lib/pterodactyl
  chmod 755 /etc/pterodactyl /var/run/wings 2>/dev/null || true
}

hkz_wings_bin() {
  if [ -x /usr/local/bin/wings ]; then
    printf '%s' /usr/local/bin/wings
    return 0
  fi
  if [ -x /usr/bin/wings ]; then
    printf '%s' /usr/bin/wings
    return 0
  fi
  return 1
}

hkz_wings_link_binary() {
  local bin
  bin=$(hkz_wings_bin 2>/dev/null) || return 1
  ln -sf "$bin" /usr/bin/wings 2>/dev/null || true
  ln -sf "$bin" /usr/local/bin/wings 2>/dev/null || true
  chmod 755 "$bin" 2>/dev/null || true
}

hkz_wings_ensure_binary() {
  local url dest arch
  hkz_wings_bin >/dev/null 2>&1 && { hkz_wings_link_binary; return 0; }
  [ -z "${ARCH:-}" ] && detect_os 2>/dev/null || true
  arch="${ARCH:-amd64}"
  url="${WINGS_DL_BASE_URL}${arch}"
  dest=/usr/local/bin/wings
  msg_step "$(hkz_t wings_install_bin)"
  hkz_ensure_wings_etc
  log "[wings] download: $url"
  hkz_fetch_url "$url" "$dest" || {
    msg_err "$(hkz_t wings_install_bin_fail)"
    return 1
  }
  chmod 755 "$dest"
  hkz_wings_link_binary
  msg_ok "$(hkz_t wings_dl_ok)"
  return 0
}

hkz_wings_normalize_deploy_cmd() {
  local cmd="$1" bin
  bin=$(hkz_wings_bin 2>/dev/null) || bin=/usr/local/bin/wings
  printf '%s' "$cmd" | sed -E \
    -e 's#cd[[:space:]]+/etc/pterodactyl[[:space:]]*&&[[:space:]]*##' \
    -e "s#(^|[;&|[:space:]])(sudo[[:space:]]+)?wings([[:space:]]+)#\1\2${bin}\3#g" \
    -e "s#^sudo[[:space:]]+${bin}#${bin}#g"
}

hkz_wings_config_path() {
  local f
  for f in /etc/pterodactyl/config.yml /etc/pterodactyl/config.yaml; do
    [ -f "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

hkz_dns_servers() {
  printf '%s %s %s' "${HKZ_DNS_1:-1.1.1.1}" "${HKZ_DNS_2:-8.8.8.8}" "${HKZ_DNS_3:-9.9.9.9}"
}

hkz_host_apply_dns() {
  local dns1 dns2 dns3 iface
  read -r dns1 dns2 dns3 <<<"$(hkz_dns_servers)"
  if command -v resolvectl >/dev/null 2>&1 && systemctl list-unit-files systemd-resolved.service 2>/dev/null | grep -q systemd-resolved; then
    mkdir -p /etc/systemd/resolved.conf.d
    cat >/etc/systemd/resolved.conf.d/hkz-dns.conf <<EOF
[Resolve]
DNS=${dns1} ${dns2} ${dns3}
FallbackDNS=
Domains=~.
DNSStubListener=yes
EOF
    iface=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    if [ -n "$iface" ]; then
      resolvectl dns "$iface" "$dns1" "$dns2" "$dns3" 2>/dev/null || true
      resolvectl domain "$iface" '~.' 2>/dev/null || true
    fi
    systemctl enable systemd-resolved 2>/dev/null || true
    systemctl restart systemd-resolved 2>/dev/null || true
    resolvectl flush-caches 2>/dev/null || true
  else
    if [ -L /etc/resolv.conf ]; then
      rm -f /etc/resolv.conf
    fi
    printf 'nameserver %s\nnameserver %s\nnameserver %s\noptions timeout:2 attempts:3\n' \
      "$dns1" "$dns2" "$dns3" >/etc/resolv.conf
  fi
  msg_ok "$(hkz_t host_dns_set) ${dns1} ${dns2} ${dns3}"
  return 0
}

hkz_wings_apply_docker_dns() {
  local cfg dns1 dns2 dns3
  read -r dns1 dns2 dns3 <<<"$(hkz_dns_servers)"
  dns1="${1:-$dns1}"
  dns2="${2:-$dns2}"
  dns3="${3:-$dns3}"
  cfg=$(hkz_wings_config_path 2>/dev/null) || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  DNS1="$dns1" DNS2="$dns2" DNS3="$dns3" CFG="$cfg" python3 - <<'PY'
import os, pathlib, re
cfg = pathlib.Path(os.environ["CFG"])
dns = [os.environ["DNS1"], os.environ["DNS2"], os.environ["DNS3"]]
lines = cfg.read_text(encoding="utf-8").splitlines(keepends=True)
out = []
i = 0
replaced = False
while i < len(lines):
    if re.match(r"^[ \t]*dns:[ \t]*$", lines[i]):
        indent = re.match(r"^([ \t]*)", lines[i]).group(1) or "    "
        item = indent + "  "
        out.append(f"{indent}dns:\n")
        for d in dns:
            out.append(f"{item}- {d}\n")
        i += 1
        while i < len(lines) and re.match(r"^[ \t]+-[ \t].*$", lines[i].rstrip("\n")):
            i += 1
        replaced = True
        continue
    out.append(lines[i])
    i += 1
text = "".join(out)
if not replaced:
    block = (
        "    dns:\n"
        f"      - {dns[0]}\n"
        f"      - {dns[1]}\n"
        f"      - {dns[2]}\n"
    )
    if re.search(r"(?m)^  network:\s*$", text):
        text = re.sub(r"(?m)^(  network:\s*\n)", r"\1" + block, text, count=1)
    elif re.search(r"(?m)^docker:\s*$", text):
        text = re.sub(r"(?m)^(docker:\s*\n)", r"\1  network:\n" + block, text, count=1)
    else:
        text = text.rstrip() + "\n\ndocker:\n  network:\n" + block
cfg.write_text(text, encoding="utf-8")
print(cfg)
PY
  [ $? -eq 0 ] || return 1
  msg_ok "$(hkz_t wings_dns_set) ${dns1} ${dns2} ${dns3}"
  return 0
}

hkz_wings_install_dns_hook() {
  local src script_path="/usr/local/lib/hkz/wings-dns-fix.sh"
  local drop_in_dir="/etc/systemd/system/wings.service.d"
  mkdir -p /usr/local/lib/hkz "$drop_in_dir"
  src="${CONFIGS_DIR:-}/wings-dns-fix.sh"
  [ -f "$src" ] || src="$(dirname "${BASH_SOURCE[0]}")/../configs/wings-dns-fix.sh"
  [ -f "$src" ] || return 1
  cp -f "$src" "$script_path"
  chmod 755 "$script_path"
  cat >"${drop_in_dir}/hkz-dns.conf" <<EOF
[Service]
ExecStartPre=-${script_path}
EOF
  systemctl daemon-reload 2>/dev/null || true
  return 0
}

hkz_container_dns_wanted() {
  [ "${INSTALL_CONTAINER_DNS:-false}" = true ] && return 0
  [ -f "${HKZ_STAMP_DIR}/container-dns.enabled" ] && return 0
  return 1
}

hkz_mark_container_dns() {
  mkdir -p "$HKZ_STAMP_DIR"
  date -Iseconds >"${HKZ_STAMP_DIR}/container-dns.enabled"
}

hkz_install_container_dns_service() {
  hkz_container_dns_wanted || return 0
  mkdir -p /usr/local/lib/hkz
  cat >/usr/local/lib/hkz/hkz-container-dns.sh <<'EOF'
#!/bin/bash
set +e
DNS_CONTENT='nameserver 1.1.1.1
nameserver 8.8.8.8
nameserver 9.9.9.9
options timeout:2 attempts:3
'
hkz_apply_one() {
  local id full path
  id="$1"
  [ -n "$id" ] || return 0
  full=$(docker inspect -f '{{.Id}}' "$id" 2>/dev/null) || return 0
  path="/var/lib/docker/containers/${full}/resolv.conf"
  [ -f "$path" ] || return 0
  printf '%s' "$DNS_CONTENT" >"$path"
}
hkz_apply_all() {
  local id nets
  for id in $(docker ps -q 2>/dev/null); do
    nets=$(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$id" 2>/dev/null || true)
    case " $nets " in
      *" pterodactyl_nw "*) hkz_apply_one "$id" ;;
    esac
  done
}
while true; do
  hkz_apply_all
  sleep 10
done
EOF
  chmod 755 /usr/local/lib/hkz/hkz-container-dns.sh
  cat >/etc/systemd/system/hkz-container-dns.service <<'EOF'
[Unit]
Description=HKZ inject public DNS into Pterodactyl containers
After=docker.service wings.service
Requires=docker.service

[Service]
Type=simple
ExecStart=/usr/local/lib/hkz/hkz-container-dns.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload 2>/dev/null || true
  systemctl enable --now hkz-container-dns.service 2>/dev/null || true
  hkz_mark_container_dns
  msg_ok "$(hkz_t container_dns_ok)"
  return 0
}

hkz_remove_container_dns_service() {
  systemctl disable --now hkz-container-dns.service 2>/dev/null || true
  rm -f /etc/systemd/system/hkz-container-dns.service 2>/dev/null || true
  rm -f /usr/local/lib/hkz/hkz-container-dns.sh 2>/dev/null || true
  rm -f "${HKZ_STAMP_DIR}/container-dns.enabled" 2>/dev/null || true
  systemctl daemon-reload 2>/dev/null || true
  return 0
}

hkz_wings_restart_with_dns() {
  hkz_host_apply_dns || true
  hkz_wings_apply_docker_dns "$@" || return 1
  hkz_install_container_dns_service || true
  docker network rm pterodactyl_nw 2>/dev/null || true
  systemctl restart wings 2>/dev/null || true
  return 0
}

hkz_apply_all_dns() {
  hkz_host_apply_dns || true
  if hkz_wings_config_path >/dev/null 2>&1; then
    hkz_wings_apply_docker_dns || msg_warn "$(hkz_t wings_dns_fail)"
  fi
  hkz_install_container_dns_service || true
  return 0
}

hkz_wings_ssl_cert_path() {
  local cfg="$1"
  awk '
    /^api:/ { in_api = 1 }
    in_api && /^  ssl:/ { in_ssl = 1 }
    in_ssl && /^    cert:/ {
      sub(/^[^:]*:[[:space:]]*/, "")
      gsub(/["'\'']/, "")
      print
      exit
    }
  ' "$cfg"
}

hkz_wings_ssl_enabled() {
  local cfg="$1"
  awk '
    /^api:/ { in_api = 1 }
    in_api && /^  ssl:/ { in_ssl = 1 }
    in_ssl && /^    enabled:[[:space:]]*true/ { print "1"; exit }
    in_ssl && /^  [a-zA-Z]/ && !/^  ssl:/ { in_ssl = 0 }
  ' "$cfg"
}

hkz_wings_cert_domain() {
  basename "$(dirname "$1")"
}

hkz_wings_open_cert_ports() {
  command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi active && {
    ufw allow 80/tcp 2>/dev/null || true
    ufw allow 443/tcp 2>/dev/null || true
  }
  command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active firewalld >/dev/null 2>&1 && {
    firewall-cmd --permanent --add-service=http 2>/dev/null || true
    firewall-cmd --permanent --add-service=https 2>/dev/null || true
    firewall-cmd --reload 2>/dev/null || true
  }
}

hkz_wings_open_daemon_ports() {
  local opened=0
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi active; then
    ufw allow 8080/tcp comment 'Wings API' 2>/dev/null || ufw allow 8080/tcp 2>/dev/null || true
    ufw allow 2022/tcp comment 'Wings SFTP' 2>/dev/null || ufw allow 2022/tcp 2>/dev/null || true
    ufw reload 2>/dev/null || true
    opened=1
  fi
  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active firewalld >/dev/null 2>&1; then
    firewall-cmd --permanent --add-port=8080/tcp 2>/dev/null || true
    firewall-cmd --permanent --add-port=2022/tcp 2>/dev/null || true
    firewall-cmd --reload 2>/dev/null || true
    opened=1
  fi
  if [ "$opened" = 1 ]; then
    msg_ok "$(hkz_t wings_fw_ports_ok 2>/dev/null || echo 'firewall: 8080 + 2022 open')"
  fi
  return 0
}

hkz_wings_show_cert_files() {
  local domain="$1" f
  for f in fullchain.pem privkey.pem cert.pem; do
    [ -f "/etc/letsencrypt/live/${domain}/${f}" ] && echo -e "  ${C_DIM}/etc/letsencrypt/live/${domain}/${f}${C_RESET}"
  done
}

hkz_wings_nginx_paths() {
  case "${OS:-}" in
    ubuntu|debian)
      NGINX_AVAIL=/etc/nginx/sites-available
      NGINX_ENABL=/etc/nginx/sites-enabled
      ;;
    rocky|almalinux)
      NGINX_AVAIL=/etc/nginx/conf.d
      NGINX_ENABL=/etc/nginx/conf.d
      ;;
    *)
      return 1
      ;;
  esac
  export NGINX_AVAIL NGINX_ENABL
}

hkz_nginx_utf8_sanitize() {
  local f real
  for f in \
    /etc/nginx/nginx.conf \
    /etc/nginx/sites-enabled/* \
    /etc/nginx/sites-available/* \
    /etc/nginx/conf.d/*; do
    [ -e "$f" ] || continue
    [ -d "$f" ] && continue
    real=$(readlink -f "$f" 2>/dev/null || echo "$f")
    [ -f "$real" ] || continue
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$real" <<'PY' 2>/dev/null || true
import pathlib, sys
p = pathlib.Path(sys.argv[1])
raw = p.read_bytes()
text = None
for enc in ("utf-8", "utf-8-sig", "cp1251", "cp866", "latin-1"):
    try:
        text = raw.decode(enc)
        break
    except UnicodeDecodeError:
        continue
if text is None:
    text = raw.decode("latin-1", errors="replace")
text = text.replace("\r\n", "\n").replace("\r", "\n")
if text.startswith("\ufeff"):
    text = text.lstrip("\ufeff")
p.write_bytes(text.encode("utf-8"))
PY
    elif command -v iconv >/dev/null 2>&1; then
      if ! iconv -f UTF-8 -t UTF-8 "$real" >/dev/null 2>&1; then
        iconv -f CP1251 -t UTF-8 "$real" >"${real}.hkzutf8" 2>/dev/null \
          && mv -f "${real}.hkzutf8" "$real" \
          || rm -f "${real}.hkzutf8"
      fi
      sed -i 's/\r$//' "$real" 2>/dev/null || true
    fi
  done
  return 0
}

hkz_nginx_detect_paths() {
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  case "${OS:-}" in
    rocky|almalinux)
      NGINX_AVAIL=/etc/nginx/conf.d
      NGINX_ENABL=/etc/nginx/conf.d
      ;;
    *)
      if [ -d /etc/nginx/sites-available ] || grep -qE 'sites-enabled' /etc/nginx/nginx.conf 2>/dev/null; then
        mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
        NGINX_AVAIL=/etc/nginx/sites-available
        NGINX_ENABL=/etc/nginx/sites-enabled
      else
        mkdir -p /etc/nginx/conf.d
        NGINX_AVAIL=/etc/nginx/conf.d
        NGINX_ENABL=/etc/nginx/conf.d
      fi
      ;;
  esac
  export NGINX_AVAIL NGINX_ENABL
}

hkz_nginx_ensure_sites_include() {
  local conf=/etc/nginx/nginx.conf
  [ -f "$conf" ] || return 0
  if [ "${NGINX_ENABL:-}" = /etc/nginx/sites-enabled ]; then
    mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
    if ! grep -qE 'include[[:space:]]+/etc/nginx/sites-enabled' "$conf" 2>/dev/null; then
      if grep -qE 'include[[:space:]]+/etc/nginx/conf\.d/\*\.conf;' "$conf" 2>/dev/null; then
        sed -i '/include[[:space:]]\+\/etc\/nginx\/conf\.d\/\*\.conf;/a\    include /etc/nginx/sites-enabled/*;' "$conf"
      else
        sed -i '/http[[:space:]]*{/a\    include /etc/nginx/sites-enabled/*;' "$conf"
      fi
    fi
  fi
  return 0
}

hkz_nginx_add_official_repo() {
  local codename keyring=/usr/share/keyrings/nginx-archive-keyring.gpg
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  case "${OS:-}" in
    ubuntu|debian)
      command -v curl >/dev/null 2>&1 || install_packages curl ca-certificates gnupg || true
      command -v gpg >/dev/null 2>&1 || install_packages gnupg || true
      codename=$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-}")
      [ -n "$codename" ] || return 1
      rm -f "$keyring"
      curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --batch --yes --dearmor -o "$keyring" 2>/dev/null || return 1
      chmod 644 "$keyring" 2>/dev/null || true
      if [ "$OS" = ubuntu ]; then
        printf 'deb [signed-by=%s] http://nginx.org/packages/ubuntu %s nginx\n' "$keyring" "$codename" \
          >/etc/apt/sources.list.d/nginx.list
      else
        printf 'deb [signed-by=%s] http://nginx.org/packages/debian %s nginx\n' "$keyring" "$codename" \
          >/etc/apt/sources.list.d/nginx.list
      fi
      printf 'Package: *\nPin: origin nginx.org\nPin-Priority: 900\n' >/etc/apt/preferences.d/99nginx
      return 0
      ;;
    rocky|almalinux)
      cat >/etc/yum.repos.d/nginx.repo <<EOF
[nginx-stable]
name=nginx stable repo
baseurl=http://nginx.org/packages/centos/\$releasever/\$basearch/
gpgcheck=1
enabled=1
gpgkey=https://nginx.org/keys/nginx_signing.key
module_hotfixes=true
EOF
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

hkz_nginx_ensure_latest() {
  local before after
  if [ "${HKZ_NGINX_LATEST_DONE:-0}" = 1 ]; then
    hkz_nginx_detect_paths
    return 0
  fi
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  msg_step "$(hkz_t nginx_update 2>/dev/null || echo 'Nginx update')"
  before=$(nginx -v 2>&1 | sed -n 's/.*nginx\///p' | tr -d '\r' || true)

  case "${OS:-}" in
    ubuntu|debian)
      hkz_nginx_add_official_repo || true
      update_repos || true
      DEBIAN_FRONTEND=noninteractive hkz_apt_get -y install nginx 2>/dev/null \
        || install_packages nginx || return 1
      DEBIAN_FRONTEND=noninteractive hkz_apt_get -y --only-upgrade install nginx 2>/dev/null || true
      ;;
    rocky|almalinux)
      hkz_nginx_add_official_repo || true
      dnf -y install nginx 2>/dev/null || install_packages nginx || return 1
      dnf -y upgrade nginx 2>/dev/null || true
      ;;
    *)
      install_packages nginx || return 1
      ;;
  esac

  hkz_nginx_detect_paths
  hkz_nginx_ensure_sites_include
  after=$(nginx -v 2>&1 | sed -n 's/.*nginx\///p' | tr -d '\r' || true)
  if [ -n "$after" ]; then
    if [ -n "$before" ] && [ "$before" != "$after" ]; then
      msg_ok "$(hkz_t nginx_updated 2>/dev/null || echo 'Nginx updated'): ${before} → ${after}"
    else
      msg_ok "$(hkz_t nginx_ready 2>/dev/null || echo 'Nginx ready'): ${after}"
    fi
  else
    msg_ok "$(hkz_t nginx_ready 2>/dev/null || echo 'Nginx ready')"
  fi
  HKZ_NGINX_LATEST_DONE=1
  export HKZ_NGINX_LATEST_DONE
  return 0
}

hkz_nginx_disable_default_site() {
  rm -f /etc/nginx/sites-enabled/default 2>/dev/null || true
  if [ -f /etc/nginx/conf.d/default.conf ]; then
    mv -f /etc/nginx/conf.d/default.conf /etc/nginx/conf.d/default.conf.disabled 2>/dev/null || true
  fi
}

hkz_nginx_align_web_user() {
  local conf=/etc/nginx/nginx.conf want cur
  [ -f "$conf" ] || return 0
  hkz_set_web_user 2>/dev/null || true
  want="${WEB_USER:-www-data}"
  case "${OS:-}" in
    ubuntu|debian) want=www-data ;;
  esac
  cur=$(awk '/^[[:space:]]*user[[:space:]]/ {gsub(/;/,""); print $2; exit}' "$conf" 2>/dev/null || true)
  if [ -n "$want" ] && [ "$cur" != "$want" ]; then
    if grep -qE '^[[:space:]]*user[[:space:]]' "$conf" 2>/dev/null; then
      sed -i -E "s|^[[:space:]]*user[[:space:]]+[^;]+;|user ${want};|" "$conf"
    else
      sed -i "1i user ${want};" "$conf"
    fi
  fi
  if id nginx >/dev/null 2>&1 && [ "$want" = www-data ]; then
    usermod -aG www-data nginx 2>/dev/null || true
  fi
  return 0
}

hkz_php_socket_fix_access() {
  local pool s
  hkz_detect_php_socket 2>/dev/null || return 0
  s="$PHP_SOCKET"
  chown "${WEB_USER:-www-data}:${WEB_GROUP:-www-data}" "$s" 2>/dev/null || true
  chmod 0660 "$s" 2>/dev/null || true
  for pool in /etc/php/*/fpm/pool.d/www.conf /etc/php-fpm.d/www.conf /etc/php-fpm.d/pterodactyl.conf; do
    [ -f "$pool" ] || continue
    if grep -qE '^[[:space:]]*;?listen\.owner[[:space:]]*=' "$pool" 2>/dev/null; then
      sed -i -E "s|^[[:space:]]*;?listen\.owner[[:space:]]*=.*|listen.owner = ${WEB_USER:-www-data}|" "$pool"
    else
      echo "listen.owner = ${WEB_USER:-www-data}" >>"$pool"
    fi
    if grep -qE '^[[:space:]]*;?listen\.group[[:space:]]*=' "$pool" 2>/dev/null; then
      sed -i -E "s|^[[:space:]]*;?listen\.group[[:space:]]*=.*|listen.group = ${WEB_GROUP:-www-data}|" "$pool"
    else
      echo "listen.group = ${WEB_GROUP:-www-data}" >>"$pool"
    fi
    if grep -qE '^[[:space:]]*;?listen\.mode[[:space:]]*=' "$pool" 2>/dev/null; then
      sed -i -E 's|^[[:space:]]*;?listen\.mode[[:space:]]*=.*|listen.mode = 0660|' "$pool"
    else
      echo 'listen.mode = 0660' >>"$pool"
    fi
  done
  if id nginx >/dev/null 2>&1; then
    usermod -aG "${WEB_GROUP:-www-data}" nginx 2>/dev/null || true
  fi
  return 0
}

hkz_nginx_verify_panel() {
  local host code url attempt=1
  msg_step "$(hkz_t panel_nginx_verify 2>/dev/null || echo 'Nginx verify')"
  hkz_nginx_align_web_user
  hkz_nginx_disable_default_site
  hkz_ensure_php_fpm || {
    msg_err "$(hkz_t panel_php_fpm_fail)"
    return 1
  }
  hkz_php_socket_fix_access
  hkz_nginx_sync_php_socket 2>/dev/null || true
  hkz_nginx_utf8_sanitize 2>/dev/null || true
  if ! nginx -t >>"${LOG_PATH:-/dev/null}" 2>&1; then
    msg_err "$(hkz_t ssl_nginx_test_fail)"
    nginx -t 2>&1 | tail -n 20 >>"${LOG_PATH:-/dev/null}" || true
    return 1
  fi
  systemctl enable nginx 2>/dev/null || true
  systemctl restart nginx 2>/dev/null || systemctl reload nginx 2>/dev/null || true
  sleep 1

  host="${FQDN:-localhost}"
  host=${host#http://}
  host=${host#https://}
  host=${host%%/*}

  while [ "$attempt" -le 3 ]; do
    if type hkz_panel_http_probe >/dev/null 2>&1 && hkz_panel_http_probe; then
      msg_ok "$(hkz_t panel_nginx_verify_ok 2>/dev/null || echo 'Nginx OK (no 502)')"
      return 0
    fi
    code=0
    for url in "https://127.0.0.1/" "http://127.0.0.1/"; do
      code=$(curl -sk -o /dev/null -w '%{http_code}' --connect-timeout 3 -H "Host: ${host}" "$url" 2>/dev/null) || code=0
      [ "$code" != 000 ] && [ "$code" != 0 ] && break
    done
    case "$code" in
      502|503)
        msg_warn "$(hkz_t panel_nginx_502 2>/dev/null || echo '502/503 — fixing PHP-FPM socket') (${code})"
        hkz_nginx_align_web_user
        hkz_php_socket_fix_access
        hkz_ensure_php_fpm || true
        hkz_nginx_sync_php_socket 2>/dev/null || true
        systemctl restart nginx 2>/dev/null || true
        sleep 2
        ;;
      *)
        break
        ;;
    esac
    attempt=$((attempt + 1))
  done

  if type hkz_panel_http_probe >/dev/null 2>&1 && hkz_panel_http_probe; then
    msg_ok "$(hkz_t panel_nginx_verify_ok 2>/dev/null || echo 'Nginx OK (no 502)')"
    return 0
  fi
  msg_warn "$(hkz_t panel_nginx_verify_fail 2>/dev/null || echo 'Nginx verify failed — check PHP-FPM / socket')"
  return 1
}

hkz_nginx_apply_panel_config() {
  local domain="${1:-}" tpl conf mode=http
  local configs="${CONFIGS_DIR:-}"
  [ -z "$configs" ] && configs="$(cd "$(dirname "${BASH_SOURCE[0]}")/../configs" 2>/dev/null && pwd)"
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  hkz_nginx_detect_paths
  hkz_set_web_user 2>/dev/null || true
  hkz_resolve_php_fpm_env 2>/dev/null || true
  hkz_nginx_align_web_user
  hkz_ensure_php_fpm 2>/dev/null || true
  hkz_detect_php_socket 2>/dev/null || true
  hkz_php_socket_fix_access 2>/dev/null || true
  [ -n "${PANEL_DIR:-}" ] || hkz_resolve_panel_dir 2>/dev/null || true
  [ -f "${PANEL_DIR}/artisan" ] || return 1

  if [ -z "$domain" ]; then
    domain="${FQDN:-}"
  fi
  if [ -z "$domain" ] && type hkz_ssl_detect_domain >/dev/null 2>&1; then
    domain=$(hkz_ssl_detect_domain 2>/dev/null || true)
  fi
  if [ -z "$domain" ]; then
    domain=$(hkz_panel_env_val APP_URL 2>/dev/null | sed -E 's#https?://##; s#/.*##; s/[[:space:]]//g')
  fi
  [ -n "$domain" ] || return 1

  if [ -f "/etc/letsencrypt/live/${domain}/fullchain.pem" ] \
    && [ -f "/etc/letsencrypt/live/${domain}/privkey.pem" ]; then
    mode=ssl
  fi

  if [ "$mode" = ssl ]; then
    tpl="${configs}/nginx_ssl.conf"
  else
    tpl="${configs}/nginx.conf"
  fi
  [ -f "$tpl" ] || return 1

  mkdir -p "${NGINX_AVAIL}" "${NGINX_ENABL}"
  conf="${NGINX_AVAIL}/pterodactyl.conf"
  cp "$tpl" "$conf"
  sed -i "s|@FQDN@|${domain}|g" "$conf"
  sed -i "s|@PHP_SOCKET@|${PHP_SOCKET}|g" "$conf"
  sed -i "s|@PANEL_DIR@|${PANEL_DIR}|g" "$conf"

  if [ "${NGINX_ENABL}" != "${NGINX_AVAIL}" ]; then
    ln -sfn "$conf" "${NGINX_ENABL}/pterodactyl.conf"
    rm -f "${NGINX_ENABL}/default" 2>/dev/null || true
  fi
  hkz_nginx_disable_default_site

  if nginx -v 2>&1 | grep -qE 'nginx/1\.(2[5-9]|[3-9])|/2\.'; then
    if grep -qE 'listen[[:space:]]+443[[:space:]]+ssl[[:space:]]+http2' "$conf" 2>/dev/null; then
      sed -i -E 's/listen[[:space:]]+443[[:space:]]+ssl[[:space:]]+http2;/listen 443 ssl;\n    http2 on;/' "$conf"
    fi
  fi

  hkz_nginx_ensure_sites_include
  hkz_nginx_utf8_sanitize
  nginx -t >>"${LOG_PATH:-/dev/null}" 2>&1 || return 1
  systemctl enable nginx 2>/dev/null || true
  systemctl restart nginx 2>/dev/null || systemctl reload nginx 2>/dev/null || true
  msg_ok "$(hkz_t panel_nginx_ok) (${mode})"
  hkz_nginx_verify_panel || true
  return 0
}

hkz_nginx_bootstrap() {
  local domain="${1:-}"
  hkz_nginx_ensure_latest || return 1
  hkz_nginx_detect_paths
  hkz_nginx_ensure_sites_include
  hkz_nginx_utf8_sanitize
  if [ -f "${PANEL_DIR:-}/artisan" ] || [ -n "${FQDN:-}" ]; then
    hkz_nginx_apply_panel_config "$domain" || true
  fi
  return 0
}

hkz_wings_ensure_certbot_nginx() {
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  if command -v certbot >/dev/null 2>&1 && certbot plugins 2>/dev/null | grep -qi nginx; then
    return 0
  fi
  msg_step "$(hkz_t wings_ssl_install_certbot)"
  case "${OS:-}" in
    ubuntu|debian|rocky|almalinux)
      install_packages certbot python3-certbot-nginx || return 1
      ;;
    *)
      install_packages certbot || return 1
      ;;
  esac
}

hkz_wings_configure_nginx() {
  local domain="$1" conf
  [ -n "$domain" ] || return 1
  hkz_wings_nginx_paths || return 1
  conf="${NGINX_AVAIL}/wings-node.conf"
  printf '%s\n' \
    'server {' \
    '    listen 80;' \
    "    server_name ${domain};" \
    '' \
    '    access_log /var/log/nginx/wings-node.access.log;' \
    '    error_log  /var/log/nginx/wings-node.error.log;' \
    '' \
    '    location / {' \
    "        return 200 '';" \
    '        add_header Content-Type text/plain;' \
    '    }' \
    '}' \
    >"$conf"
  if [ "${OS:-}" = ubuntu ] || [ "${OS:-}" = debian ]; then
    ln -sfn "$conf" "${NGINX_ENABL}/wings-node.conf"
  fi
  if ! command -v nginx >/dev/null 2>&1; then
    hkz_nginx_ensure_latest || install_packages nginx || return 1
  fi
  hkz_nginx_utf8_sanitize
  nginx -t
  systemctl enable nginx 2>/dev/null || true
  systemctl restart nginx
}

hkz_wings_setup_node_ssl() {
  local domain="$1" mail="$2" rc certbot_cmd=()
  [ -n "$domain" ] || return 1
  hkz_fqdn_is_ip "$domain" && return 1
  if [ -f "/etc/letsencrypt/live/${domain}/fullchain.pem" ]; then
    msg_ok "$(hkz_t wings_ssl_exists) ${domain}"
    hkz_wings_show_cert_files "$domain"
    return 0
  fi
  [ -z "$mail" ] && mail="${WINGS_EMAIL:-${EMAIL:-}}"
  msg_step "SSL"
  hkz_wings_open_cert_ports
  hkz_wings_ensure_certbot_nginx || return 1
  hkz_wings_configure_nginx "$domain" || return 1
  hkz_nginx_utf8_sanitize
  if [ -n "$mail" ]; then
    certbot_cmd=(certbot --nginx --redirect --non-interactive --agree-tos --no-eff-email --email "$mail" -d "$domain")
    echo -e "  ${C_DIM}certbot --nginx -d ${domain} --email ${mail}${C_RESET}"
  else
    certbot_cmd=(certbot --nginx --redirect --non-interactive --agree-tos --register-unsafely-without-email -d "$domain")
    echo -e "  ${C_DIM}certbot --nginx -d ${domain}${C_RESET}"
  fi
  echo ""
  set -o pipefail
  if [ -n "${LOG_PATH:-}" ]; then
    "${certbot_cmd[@]}" 2>&1 | tee -a "$LOG_PATH"
  else
    "${certbot_cmd[@]}"
  fi
  rc=$?
  set +o pipefail
  systemctl reload nginx 2>/dev/null || systemctl restart nginx 2>/dev/null || true
  if [ -f "/etc/letsencrypt/live/${domain}/fullchain.pem" ]; then
    msg_ok "$(hkz_t wings_ssl_issue_ok) ${domain}"
    hkz_wings_show_cert_files "$domain"
    return 0
  fi
  log "[wings] certbot --nginx exit=$rc domain=$domain"
  msg_err "$(hkz_t wings_ssl_cert_fail)"
  return 1
}

hkz_wings_issue_cert() {
  hkz_wings_setup_node_ssl "$1" "$2"
}

hkz_wings_disable_ssl() {
  local cfg="$1" tmp
  [ -n "$cfg" ] && [ -f "$cfg" ] || return 1
  [ -n "$(hkz_wings_ssl_enabled "$cfg")" ] || return 0
  tmp=$(mktemp)
  awk '
    /^api:/ { in_api = 1 }
    in_api && /^  ssl:/ { in_ssl = 1 }
    in_ssl && /^    enabled:/ {
      sub(/true/, "false")
      print
      next
    }
    in_ssl && /^  [a-zA-Z]/ && !/^  ssl:/ { in_ssl = 0 }
    { print }
  ' "$cfg" >"$tmp" && mv -f "$tmp" "$cfg"
  msg_info "$(hkz_t wings_ssl_disabled)"
}

hkz_wings_apply_config_ssl() {
  local domain="$1" cfg cert key
  [ -n "$domain" ] || return 1
  cfg=$(hkz_wings_config_path 2>/dev/null) || return 1
  cert="/etc/letsencrypt/live/${domain}/fullchain.pem"
  key="/etc/letsencrypt/live/${domain}/privkey.pem"
  [ -f "$cert" ] && [ -f "$key" ] || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  CERT="$cert" KEY="$key" CFG="$cfg" python3 - <<'PY'
import os, pathlib, re, sys
cfg = pathlib.Path(os.environ["CFG"])
cert, key = os.environ["CERT"], os.environ["KEY"]
lines = cfg.read_text(encoding="utf-8").splitlines(keepends=True)
in_api = in_ssl = False
ssl_start = ssl_end = api_idx = port_idx = None
i = 0
while i < len(lines):
    line = lines[i]
    if re.match(r"^api:\s*$", line):
        in_api, in_ssl, api_idx = True, False, i
        i += 1
        continue
    if in_api:
        if re.match(r"^[a-zA-Z]", line):
            in_api = in_ssl = False
        elif re.match(r"^  ssl:\s*$", line):
            ssl_start = i
            i += 1
            while i < len(lines) and (lines[i].startswith("    ") or lines[i].strip() == ""):
                i += 1
            ssl_end = i
            continue
        elif re.match(r"^  port:", line):
            port_idx = i
    i += 1
new_ssl = [
    "  ssl:\n",
    "    enabled: true\n",
    f"    cert: {cert}\n",
    f"    key: {key}\n",
]
if ssl_start is not None:
    lines = lines[:ssl_start] + new_ssl + lines[ssl_end:]
elif port_idx is not None:
    lines = lines[: port_idx + 1] + new_ssl + lines[port_idx + 1 :]
elif api_idx is not None:
    lines = lines[: api_idx + 1] + new_ssl + lines[api_idx + 1 :]
else:
    sys.exit(1)
cfg.write_text("".join(lines), encoding="utf-8")
print(cfg)
PY
  [ $? -eq 0 ] || return 1
  msg_ok "$(hkz_t wings_ssl_config_ok) ${domain}"
  return 0
}

hkz_wings_fix_config_ssl() {
  local cfg cert
  cfg=$(hkz_wings_config_path 2>/dev/null) || return 0
  [ -n "$cfg" ] || return 0
  [ -n "$(hkz_wings_ssl_enabled "$cfg")" ] || return 0
  cert=$(hkz_wings_ssl_cert_path "$cfg")
  [ -n "$cert" ] && [ -f "$cert" ] && return 0
  hkz_wings_disable_ssl "$cfg"
}

hkz_wings_ssl_domain() {
  local cfg cert domain="" conf
  cfg=$(hkz_wings_config_path 2>/dev/null) || cfg=""
  if [ -n "$cfg" ]; then
    cert=$(hkz_wings_ssl_cert_path "$cfg" 2>/dev/null)
    [ -n "$cert" ] && domain=$(hkz_wings_cert_domain "$cert")
  fi
  [ -n "$domain" ] && echo "$domain" && return 0
  [ -n "${WINGS_FQDN:-}" ] && ! hkz_fqdn_is_ip "${WINGS_FQDN}" 2>/dev/null && {
    echo "${WINGS_FQDN}"
    return 0
  }
  for conf in /etc/nginx/sites-available/wings-node.conf /etc/nginx/sites-enabled/wings-node.conf \
    /etc/nginx/conf.d/wings-node.conf; do
    [ -f "$conf" ] || continue
    domain=$(awk '/server_name/ { print $2; exit }' "$conf" | tr -d ';\r')
    if [ -n "$domain" ] && [ "$domain" != "_" ] && ! hkz_fqdn_is_ip "$domain" 2>/dev/null; then
      echo "$domain"
      return 0
    fi
  done
  return 1
}

hkz_wings_ensure_node_cert() {
  local domain mail
  mail="${WINGS_EMAIL:-${EMAIL:-}}"
  domain=$(hkz_wings_ssl_domain 2>/dev/null) || domain=""
  [ -n "$domain" ] || return 0
  hkz_fqdn_is_ip "$domain" && return 0
  if hkz_wings_setup_node_ssl "$domain" "$mail"; then
    hkz_wings_apply_config_ssl "$domain" || true
    return 0
  fi
  hkz_wings_fix_config_ssl
  return 1
}

hkz_wings_start() {
  systemctl reset-failed wings 2>>"${LOG_PATH:-/dev/null}" || true
  systemctl enable wings 2>>"${LOG_PATH:-/dev/null}" || true
  systemctl restart wings 2>>"${LOG_PATH:-/dev/null}" || systemctl start wings 2>>"${LOG_PATH:-/dev/null}"
}

hkz_wings_run_deploy() {
  local cmd="$1" fixed
  [ -n "$cmd" ] || return 0
  hkz_ensure_wings_etc
  hkz_wings_ensure_binary || return 1
  hkz_wings_link_binary || true
  fixed=$(hkz_wings_normalize_deploy_cmd "$cmd")
  log "[wings] deploy: $fixed"
  ( cd /etc/pterodactyl && bash -c "$fixed" )
  return $?
}

hkz_wings_files_exist() {
  [ -x /usr/local/bin/wings ] && return 0
  [ -f /etc/systemd/system/wings.service ] && return 0
  [ -f /etc/pterodactyl/config.yml ] && return 0
  [ -f /etc/pterodactyl/config.yaml ] && return 0
  [ -d /etc/pterodactyl ] && [ -n "$(ls -A /etc/pterodactyl 2>/dev/null)" ] && return 0
  [ -d /var/lib/pterodactyl/volumes ] && return 0
  [ -d /var/lib/pterodactyl ] && return 0
  return 1
}

hkz_panel_report_detect() {
  hkz_resolve_panel_dir 2>/dev/null || true
  if ! hkz_panel_files_exist; then
    return 1
  fi
  msg_info "$(hkz_t detect_panel_dir) ${PANEL_DIR}"
  [ -f "${PANEL_DIR}/artisan" ] && msg_ok "artisan"
  [ -f "${PANEL_DIR}/.env" ] && msg_ok ".env"
  [ -f "${PANEL_DIR}/public/index.php" ] && msg_ok "public/index.php"
  if hkz_panel_external_install; then
    msg_info "$(hkz_t panel_external_manage)"
  elif hkz_panel_installed_by_us; then
    msg_info "$(hkz_t panel_installed_by_us)"
  fi
  return 0
}

hkz_has_panel() { hkz_panel_files_exist; }
hkz_has_wings() { hkz_wings_files_exist; }

hkz_set_web_user() {
  [ -n "${OS:-}" ] || detect_os
  case "$OS" in
    ubuntu|debian) export WEB_USER=www-data WEB_GROUP=www-data ;;
    rocky|almalinux) export WEB_USER=nginx WEB_GROUP=nginx ;;
    *) msg_err "$(hkz_t err_os_panel) ${OS:-?}"; return 1 ;;
  esac
  return 0
}

hkz_panel_ready_for_theme() {
  [ -f "${PANEL_DIR}/artisan" ]
}

hkz_theme_catalog_file() {
  echo "${HKZ_INSTALL_DIR:-${SCRIPT_DIR:-${HKZ_OPT_DIR}}}/theme/catalog.conf"
}

hkz_theme_name_by_id() {
  local id="$1" line
  line=$(grep -E "^${id}\|" "$(hkz_theme_catalog_file)" 2>/dev/null | head -1)
  [ -n "$line" ] && echo "${line#*|}" || echo "HKZ $id"
}

hkz_blade_has_theme_marker() {
  local f="${1:-${PANEL_DIR}/resources/views/templates/wrapper.blade.php}"
  [ -f "$f" ] || return 1
  grep -qE 'data-hkz-theme-begin|HKZ-AURORA-THEME-BEGIN' "$f" 2>/dev/null
}

hkz_hkztheme_active() {
  [ -f "$HKZ_STAMP_THEME" ] && [ -s "$HKZ_STAMP_THEME" ] && return 0
  [ -f "${PANEL_DIR}/public/assets/hkz/active/client.css" ] && hkz_blade_has_theme_marker && return 0
  return 1
}

hkz_theme_current_label() {
  local id
  if ! hkz_hkztheme_active; then
    hkz_t theme_std_ptero
    return 0
  fi
  id=$(tr -d '[:space:]' <"$HKZ_STAMP_THEME" 2>/dev/null)
  [ -z "$id" ] && [ -f "${PANEL_DIR}/public/assets/hkz/active/client.css" ] && id=aurora
  [ -n "$id" ] && hkz_theme_name_by_id "$id" || hkz_t theme_hkz_generic
}

hkz_theme_pending_label() {
  case "${HKZ_THEME_CMD:-}" in
    default|standard|std|remove) hkz_t theme_std_no_hkz ;;
    *)
      local id="${HKZ_THEME_ID:-$HKZ_THEME_CMD}"
      id=$(echo "$id" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
      [ -n "$id" ] && hkz_theme_name_by_id "$id" || hkz_t theme_hkz_generic
      ;;
  esac
}

hkz_ensure_theme_pack() {
  local src="${1:-$SCRIPT_DIR}"
  local dest="${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}"
  if [ ! -f "${src}/theme/catalog.conf" ]; then
    msg_err "$(hkz_t err_theme_catalog) ${src}/theme/catalog.conf"
    return 1
  fi
  mkdir -p "${dest}/theme"
  cp -a "${src}/theme/." "${dest}/theme/"
  msg_ok "$(hkz_t ok_theme_pack) ${dest}/theme/"
  return 0
}

hkz_installer_has_legacy_nebula() {
  local dir="${1:-${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}}"
  [ -d "${dir}/assets" ] && return 0
  grep -rqi 'nebula' "${dir}/lib" "${dir}/installers" "${dir}/run.sh" "${dir}/install.sh" 2>/dev/null && return 0
  return 1
}

log() {
  echo -e "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >>"$LOG_PATH" 2>/dev/null || true
}

draw_logo() {
  local logo="${SCRIPT_DIR}/lib/logo.ascii"
  echo -e "${C_PURPLE}${C_BOLD}"
  if [ -f "$logo" ]; then
    sed 's/[[:space:]]*$//' "$logo"
  else
    printf '%s\n' \
      ' _  _ _  __ _______ _                   _         _        _ ___         _        _ _         ' \
      '| || | |/ /|_  / _ \ |_ ___ _ _ ___  __| |__ _ __| |_ _  _| |_ _|_ _  __| |_ __ _| | |___ _ _ ' \
      '| __ | '"'"' <  / /|  _/  _/ -_) '"'"'_/ _ \/ _` / _` / _|  _| || | || || '"'"' \(_-<  _/ _` | | / -_) '"'"'_|' \
      '|_||_|_|\_\/___|_|  \__\___|_| \___/\__,_\__,_\__|\__|\_, |_|___|_||_/__/\__\__,_|_|_\___|_|  ' \
      '                                                      |__/                                     '
  fi
  echo -e "${C_RESET}${C_DIM}  v${INSTALLER_VERSION}${C_RESET}"
  echo ""
}

msg_info()    { echo -e "  ${C_CYAN}>${C_RESET} $*"; log "INFO: $*"; }
msg_ok()      { echo -e "  ${C_GREEN}+${C_RESET} $*"; log "OK: $*"; }
msg_warn()    { echo -e "  ${C_YELLOW}!${C_RESET} $*"; log "WARN: $*"; }
msg_err()     { echo -e "  ${C_RED}x${C_RESET} $*" >&2; log "ERR: $*"; }
msg_step()    { echo -e "\n  ${C_BOLD}:: $*${C_RESET}\n"; }

_I18N_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "${_I18N_DIR}/i18n.sh" ] && . "${_I18N_DIR}/i18n.sh"

print_rule() {
  echo "  ----------------------------------------"
}

get_latest_release() {
  curl -fsSL -H "User-Agent: HKZPterodactylInstaller" \
    "https://api.github.com/repos/$1/releases/latest" 2>/dev/null |
    grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/'
}

hkz_curl_fetch() {
  local url="$1" dest="$2"
  [ -n "$url" ] || return 1
  command -v curl >/dev/null 2>&1 || return 1
  curl -fsSL --max-time 180 --connect-timeout 30 \
    --retry 3 --retry-delay 3 \
    -H "User-Agent: HKZPterodactylInstaller/${INSTALLER_VERSION:-dev}" \
    -o "$dest" "$url" 2>>"${LOG_PATH:-/dev/null}"
}

hkz_wget_fetch() {
  local url="$1" dest="$2"
  [ -n "$url" ] || return 1
  command -v wget >/dev/null 2>&1 || return 1
  wget -q --timeout=30 --tries=3 --user-agent="HKZPterodactylInstaller" \
    -O "$dest" "$url" 2>>"${LOG_PATH:-/dev/null}"
}

hkz_fetch_url() {
  local url="$1" dest="$2"
  rm -f "$dest" 2>/dev/null || true
  hkz_curl_fetch "$url" "$dest" && [ -s "$dest" ] && return 0
  rm -f "$dest" 2>/dev/null || true
  hkz_wget_fetch "$url" "$dest" && [ -s "$dest" ] && return 0
  rm -f "$dest" 2>/dev/null || true
  return 1
}

hkz_panel_archive_ok() {
  local a="$1"
  [ -s "$a" ] || return 1
  gzip -t "$a" 2>/dev/null || return 1
  tar -tzf "$a" 2>/dev/null | grep -qE '(^|/)artisan$' || return 1
  tar -tzf "$a" 2>/dev/null | grep -q 'resources/views/layouts/admin.blade.php' || return 1
}

hkz_panel_extract_root() {
  local extract="$1" d
  [ -f "${extract}/artisan" ] && { printf '%s' "$extract"; return 0; }
  for d in "$extract"/*; do
    [ -d "$d" ] || continue
    [ -f "${d}/artisan" ] && { printf '%s' "$d"; return 0; }
  done
  return 1
}

hkz_panel_extract_tgz() {
  local tgz="$1" dest="$2" extract tmp_root
  hkz_panel_archive_ok "$tgz" || return 1
  [ -n "$dest" ] || return 1
  extract=$(mktemp -d)
  tar -xzf "$tgz" -C "$extract" || { rm -rf "$extract"; return 1; }
  tmp_root=$(hkz_panel_extract_root "$extract" 2>/dev/null || true)
  if [ -z "$tmp_root" ]; then
    rm -rf "$extract"
    return 1
  fi
  mkdir -p "$dest"
  cp -a "${tmp_root}/." "$dest/"
  rm -rf "$extract"
  return 0
}

hkz_panel_detect_version() {
  local panel="${PANEL_DIR:-/var/www/pterodactyl}" f ver
  for f in \
    "${panel}/.version" \
    "${panel}/storage/app/version" \
    "${panel}/bootstrap/cache/version"; do
    [ -f "$f" ] || continue
    ver=$(tr -d '[:space:]' <"$f" 2>/dev/null)
    ver=${ver#v}
    [ -n "$ver" ] && { printf '%s' "$ver"; return 0; }
  done
  if [ -f "${panel}/composer.lock" ]; then
    ver=$(grep -m1 '"version":' "${panel}/composer.lock" 2>/dev/null | sed -E 's/.*"version": "([^"]+)".*/\1/')
    ver=${ver#v}
    [ -n "$ver" ] && { printf '%s' "$ver"; return 0; }
  fi
  if [ -f "${panel}/artisan" ]; then
    ver=$(cd "$panel" && php artisan p:info 2>/dev/null | sed -n 's/.*Panel Version: *//p' | head -1 | tr -d '[:space:]')
    ver=${ver#v}
    [ -n "$ver" ] && { printf '%s' "$ver"; return 0; }
  fi
  return 1
}

hkz_download() {
  local url="$1" dest="$2" label="${3:-$(hkz_t dl_file)}"
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || {
    msg_err "$(hkz_t sync_need_curl)"
    return 1
  }
  [ -n "$url" ] || { msg_err "$(hkz_t err_url_empty) ${label}"; return 1; }
  msg_info "$(hkz_t dl_start) ${label}"
  log "DOWNLOAD: $url -> $dest"
  if ! hkz_fetch_url "$url" "$dest"; then
    msg_err "$(hkz_t dl_fail) ${label}"
    return 1
  fi
  msg_ok "$(hkz_t dl_ok) ${label}"
  return 0
}

gen_passwd() {
  local length=$1 password=""
  while [ ${#password} -lt "$length" ]; do
    password=$(head -c 200 /dev/urandom | LC_ALL=C tr -dc "$password_charset" | fold -w "$length" | head -n 1)
  done
  echo "$password"
}

valid_email() { [[ $1 =~ ${email_regex} ]]; }

invalid_ip() {
  ip route get "$1" >/dev/null 2>&1
  echo $?
}

hkz_fqdn_is_ip() {
  local h="$1"
  [[ "$h" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || [ "$h" = localhost ]
}

get_machine_ip() {
  local ip=""
  if command -v ip >/dev/null 2>&1; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}')
  fi
  [ -z "$ip" ] && ip=$(hostname -I 2>/dev/null | awk '{print $1}')
  [ -z "$ip" ] && command -v ip >/dev/null 2>&1 && \
    ip=$(ip -4 addr show scope global 2>/dev/null | awk '/inet / {split($2,a,"/"); print a[1]; exit}')
  echo "$ip"
}

hkz_detect_timezone() {
  timezone=$(echo "${timezone:-}" | tr -d '[:space:]')
  if [ -n "$timezone" ]; then
    export timezone
    return 0
  fi
  local tz=""
  if command -v timedatectl >/dev/null 2>&1; then
    tz=$(timedatectl show -p Timezone --value 2>/dev/null | tr -d '[:space:]')
  fi
  if [ -z "$tz" ] && [ -f /etc/timezone ]; then
    tz=$(tr -d '[:space:]' </etc/timezone)
  fi
  if [ -z "$tz" ] && [ -e /etc/localtime ]; then
    tz=$(readlink -f /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||')
  fi
  if [ -z "$tz" ] && command -v date >/dev/null 2>&1; then
    tz=$(date +%Z 2>/dev/null)
    [ "$tz" = "UTC" ] || [ "$tz" = "GMT" ] && tz="UTC"
  fi
  [ -z "$tz" ] && tz="UTC"
  timezone="$tz"
  export timezone
}

hkz_fetch_remote_version() {
  local b64
  command -v curl >/dev/null 2>&1 || return 1
  b64=$(curl -fsSL -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${HKZ_INSTALLER_REPO}/contents/VERSION?ref=${HKZ_INSTALLER_BRANCH}" 2>/dev/null \
    | sed -n 's/.*"content"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1 | tr -d '\n')
  [ -n "$b64" ] && echo "$b64" | base64 -d 2>/dev/null | tr -d '[:space:]'
}

hkz_installer_outdated() {
  local dir="${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}"
  local lr lv rv
  [ ! -f "${dir}/install.sh" ] && return 0
  [ ! -f "${dir}/run.sh" ] && return 0
  [ ! -x /usr/local/bin/phkz ] && return 0
  [ ! -f "${dir}/VERSION" ] && return 0
  lr=""
  [ -f "${dir}/INSTALLER_REV" ] && lr=$(tr -d '[:space:]' <"${dir}/INSTALLER_REV")
  [ "$lr" != "$HKZ_INSTALLER_REV" ] && return 0
  rv=$(hkz_fetch_remote_version)
  [ -z "$rv" ] && return 1
  lv=$(tr -d '[:space:]' <"${dir}/VERSION")
  [ "$lv" != "$rv" ] && return 0
  return 1
}

hkz_download_installer() {
  command -v curl >/dev/null 2>&1 || { echo "$(hkz_t sync_need_curl)"; return 1; }
  rm -rf /opt/PterodactylHKZAutoInstaller 2>/dev/null || true
  local api="https://api.github.com/repos/${HKZ_INSTALLER_REPO}"
  local tmp auth
  GITHUB_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  [ -z "$GITHUB_TOKEN" ] && [ -f /root/.phkz_github_token ] && GITHUB_TOKEN=$(tr -d '[:space:]' </root/.phkz_github_token)
  tmp=$(mktemp -d)
  auth=(-H "Accept: application/vnd.github+json")
  [ -n "$GITHUB_TOKEN" ] && auth=(-H "Authorization: Bearer ${GITHUB_TOKEN}" -H "Accept: application/vnd.github+json")
  curl -fsSL "${auth[@]}" "${api}/tarball/${HKZ_INSTALLER_BRANCH}" -o "${tmp}/repo.tar.gz" || return 1
  tar -xzf "${tmp}/repo.tar.gz" -C "${tmp}"
  local src
  src=$(find "${tmp}" -mindepth 1 -maxdepth 1 -type d | head -1)
  mkdir -p "$HKZ_INSTALL_DIR"
  rm -rf "${HKZ_INSTALL_DIR:?}"/*
  cp -a "${src}/." "${HKZ_INSTALL_DIR}/"
  chmod +x "${HKZ_INSTALL_DIR}/install.sh" "${HKZ_INSTALL_DIR}/run.sh" "${HKZ_INSTALL_DIR}/i.sh" \
    "${HKZ_INSTALL_DIR}/installers/"*.sh 2>/dev/null || true
  sed -i 's/\r$//' "${HKZ_INSTALL_DIR}/install.sh" "${HKZ_INSTALL_DIR}/run.sh" "${HKZ_INSTALL_DIR}/i.sh" 2>/dev/null || true
  rm -rf "${tmp}"
  hkz_install_phkz_cli
  return 0
}

hkz_install_phkz_cli() {
  local dir="${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}"
  [ ! -f "${dir}/run.sh" ] && return 1
  mkdir -p /usr/local/bin
  cat > /usr/local/bin/phkz <<EOF
#!/bin/bash
export HKZ_INSTALL_DIR="${dir}"
unset HKZ_LANG HKZ_LANG_ASKED
if [ ! -f "\${HKZ_INSTALL_DIR}/run.sh" ]; then
  echo "HKZPterodactylInstaller: \${HKZ_INSTALL_DIR}"
  echo "curl -fsSL -o /tmp/run.sh https://raw.githubusercontent.com/hakyzmain/HKZPterodactylInstaller/main/run.sh"
  echo "sudo bash /tmp/run.sh"
  exit 1
fi
exec bash "\${HKZ_INSTALL_DIR}/run.sh" "\$@"
EOF
  chmod +x /usr/local/bin/phkz
  return 0
}

hkz_ensure_opt_installer() {
  [ -n "${HKZ_INSTALLER_SYNCED:-}" ] && return 0
  hkz_installer_outdated || return 0
  local lv rv
  lv=""
  [ -f "${HKZ_INSTALL_DIR}/VERSION" ] && lv=$(tr -d '[:space:]' <"${HKZ_INSTALL_DIR}/VERSION")
  rv=$(hkz_fetch_remote_version)
  if [ -z "$lv" ]; then
    echo "> $(hkz_t sync_first) ${HKZ_INSTALL_DIR} (v${rv:-?})"
  else
    echo "> $(hkz_t sync_update) ${HKZ_INSTALL_DIR} (v${lv} → v${rv:-?})"
  fi
  hkz_download_installer || {
    msg_err "$(hkz_t err_update_fail) ${HKZ_INSTALL_DIR}"
    exit 1
  }
  export HKZ_INSTALLER_SYNCED=1
  exec env HKZ_LANG="${HKZ_LANG:-ru}" HKZ_LANG_ASKED=1 bash "${HKZ_INSTALL_DIR}/install.sh" "$@"
}

hkz_resolve_fqdn() {
  if [ -z "$FQDN" ]; then
    FQDN=$(get_machine_ip)
    [ -z "$FQDN" ] && msg_err "$(hkz_t err_no_ip)" && exit 1
    msg_info "$(hkz_t err_domain_http) ${FQDN}"
  fi
  if hkz_fqdn_is_ip "$FQDN"; then
    CONFIGURE_LETSENCRYPT=false
    ASSUME_SSL=false
  fi
  export FQDN CONFIGURE_LETSENCRYPT ASSUME_SSL
}

hkz_set_var() {
  printf -v "$1" '%s' "$2"
  export "$1"
}

required_input() {
  local __resultvar=$1 result=''
  while [ -z "$result" ]; do
    echo -en "  ${2}: "
    read -r result
    [ -z "$result" ] && [ -n "${4:-}" ] && result="$4"
    [ -z "$result" ] && msg_err "${3:-$(hkz_t input_required)}" && continue
  done
  hkz_set_var "$__resultvar" "$result"
}

email_input() {
  local __resultvar=$1 result=''
  while ! valid_email "$result"; do
    echo -en "  ${2}: "
    read -r result
    valid_email "$result" || msg_err "${3}"
  done
  hkz_set_var "$__resultvar" "$result"
}

hkz_username_ok() {
  [[ "$1" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_-]{2,31}$ ]]
}

hkz_admin_password_ok() {
  [ "${#1}" -ge 8 ]
}

password_input() {
  local __resultvar=$1 result='' default="${4:-}" use_default_on_empty="${5:-0}" min_len="${6:-0}"
  while [ -z "$result" ]; do
    echo -en "  ${2}: "
    result=''
    if IFS= read -rs result </dev/tty 2>/dev/null; then
      :
    elif IFS= read -rs result; then
      :
    fi
    printf '\n'
    if [ -z "$result" ] && [ -n "$default" ]; then
      result="$default"
      [ "$use_default_on_empty" = 1 ] && msg_info "$(hkz_t ui_mysql_random_used)"
    fi
    if [ -z "$result" ]; then
      msg_err "${3}"
      continue
    fi
    if [ "$min_len" -gt 0 ] && [ "${#result}" -lt "$min_len" ]; then
      msg_err "$(hkz_t ui_pass_short 2>/dev/null || echo "password min ${min_len} chars")"
      result=''
      continue
    fi
  done
  hkz_set_var "$__resultvar" "$result"
}

username_input() {
  local __resultvar=$1 result='' default="${4:-admin}"
  while true; do
    echo -en "  ${2}: "
    read -r result
    [ -z "$result" ] && [ -n "$default" ] && result="$default"
    if [ -z "$result" ]; then
      msg_err "${3:-$(hkz_t input_required)}"
      continue
    fi
    if ! hkz_username_ok "$result"; then
      msg_err "$(hkz_t ui_username_bad 2>/dev/null || echo 'username: a-z A-Z 0-9 _ - (3-32 chars, latin only)')"
      continue
    fi
    break
  done
  hkz_set_var "$__resultvar" "$result"
}

hkz_panel_clear_install_secrets() {
  rm -f "${HKZ_STAMP_DIR}/panel-install.env"
}

hkz_panel_save_install_secrets() {
  local f="${HKZ_STAMP_DIR}/panel-install.env"
  mkdir -p "$HKZ_STAMP_DIR"
  umask 077
  {
    printf 'MYSQL_PASSWORD=%q\n' "${MYSQL_PASSWORD:-}"
    printf 'MYSQL_USER=%q\n' "${MYSQL_USER:-pterodactyl}"
    printf 'MYSQL_DB=%q\n' "${MYSQL_DB:-panel}"
    printf 'user_password=%q\n' "${user_password:-}"
    printf 'user_email=%q\n' "${user_email:-}"
    printf 'user_username=%q\n' "${user_username:-admin}"
    printf 'user_firstname=%q\n' "${user_firstname:-Admin}"
    printf 'user_lastname=%q\n' "${user_lastname:-User}"
    printf 'email=%q\n' "${email:-}"
    printf 'FQDN=%q\n' "${FQDN:-}"
    printf 'timezone=%q\n' "${timezone:-}"
    printf 'ASSUME_SSL=%q\n' "${ASSUME_SSL:-false}"
    printf 'CONFIGURE_LETSENCRYPT=%q\n' "${CONFIGURE_LETSENCRYPT:-false}"
    printf 'CONFIGURE_FIREWALL=%q\n' "${CONFIGURE_FIREWALL:-false}"
    printf 'INSTALL_CONTAINER_DNS=%q\n' "${INSTALL_CONTAINER_DNS:-false}"
    printf 'PANEL_LOCALE=%q\n' "${PANEL_LOCALE:-ru}"
    printf 'ADMIN_SKIPPED=%q\n' "${ADMIN_SKIPPED:-0}"
  } >"$f"
  chmod 600 "$f"
  if [ "${INSTALL_CONTAINER_DNS:-false}" = true ]; then
    hkz_mark_container_dns
  fi
}

hkz_panel_print_credentials() {
  local url secrets="${HKZ_STAMP_DIR}/panel-install.env"
  hkz_panel_load_install_secrets 2>/dev/null || true
  url="http://${FQDN:-localhost}"
  if [ "${CONFIGURE_LETSENCRYPT:-false}" = true ] || [ "${ASSUME_SSL:-false}" = true ] \
    || [ -f "/etc/letsencrypt/live/${FQDN}/fullchain.pem" ]; then
    url="https://${FQDN:-localhost}"
  fi
  print_rule
  msg_ok "$(hkz_t panel_url): $url"
  msg_ok "$(hkz_t panel_login_hint)"
  msg_ok "$(hkz_t panel_admin_email): ${user_email:-?}"
  msg_ok "$(hkz_t login): ${user_username:-admin}"
  [ -n "${user_password:-}" ] \
    && msg_ok "$(hkz_t panel_admin_pass): ${user_password}" \
    || msg_warn "$(hkz_t panel_admin_pass_missing)"
  msg_info "$(hkz_t panel_creds_file): ${secrets}"
  msg_ok "$(hkz_t panel_lang): $([ "${PANEL_LOCALE:-ru}" = ru ] && hkz_t lang_ru || hkz_t lang_en)"
  msg_info "$(hkz_t panel_wings_next)"
  print_rule
}

hkz_panel_load_install_secrets() {
  local f="${HKZ_STAMP_DIR}/panel-install.env"
  [ -f "$f" ] || return 1
  set -a
  source "$f"
  set +a
  return 0
}

hkz_mysql_bin() {
  command -v mariadb >/dev/null 2>&1 && { echo mariadb; return 0; }
  command -v mysql >/dev/null 2>&1 && { echo mysql; return 0; }
  return 1
}

hkz_mysql_cnf() {
  local cnf="$1" user="$2" pass="$3" host="${4:-}" user_q pass_q
  umask 077
  user_q=$(printf '%s' "$user" | sed 's/\\/\\\\/g; s/"/\\"/g')
  pass_q=$(printf '%s' "$pass" | sed 's/\\/\\\\/g; s/"/\\"/g')
  {
    printf '[client]\n'
    printf 'user="%s"\n' "$user_q"
    printf 'password="%s"\n' "$pass_q"
    [ -n "$host" ] && printf 'host=%s\n' "$host"
  } >"$cnf"
  chmod 600 "$cnf"
}

hkz_mysql_root_exec() {
  local sql="$1" bin errf rc
  bin=$(hkz_mysql_bin) || return 1
  errf=$(mktemp)
  if "$bin" -u root -N -B -e "$sql" >/dev/null 2>"$errf"; then
    rm -f "$errf"
    return 0
  fi
  if "$bin" -N -B -e "$sql" >/dev/null 2>"$errf"; then
    rm -f "$errf"
    return 0
  fi
  if command -v sudo >/dev/null 2>&1 && sudo "$bin" -N -B -e "$sql" >/dev/null 2>"$errf"; then
    rm -f "$errf"
    return 0
  fi
  [ -n "${LOG_PATH:-}" ] && [ -s "$errf" ] && printf '%s\n' "$(cat "$errf")" >>"$LOG_PATH"
  rm -f "$errf"
  return 1
}

hkz_mysql_user_exec() {
  local user="$1" pass="$2" host="$3" db="$4" sql="$5"
  local bin cnf rc=1
  bin=$(hkz_mysql_bin) || return 1
  cnf=$(mktemp)
  hkz_mysql_cnf "$cnf" "$user" "$pass" "$host"
  if [ -n "$db" ]; then
    "$bin" --defaults-extra-file="$cnf" -N -B "$db" -e "$sql" >/dev/null 2>>"${LOG_PATH:-/dev/null}" && rc=0
  else
    "$bin" --defaults-extra-file="$cnf" -N -B -e "$sql" >/dev/null 2>>"${LOG_PATH:-/dev/null}" && rc=0
  fi
  rm -f "$cnf"
  return "$rc"
}

hkz_mysql_user_query() {
  local user="$1" pass="$2" host="$3" db="$4" sql="$5"
  local bin cnf out
  bin=$(hkz_mysql_bin) || return 1
  cnf=$(mktemp)
  hkz_mysql_cnf "$cnf" "$user" "$pass" "$host"
  if [ -n "$db" ]; then
    out=$("$bin" --defaults-extra-file="$cnf" -N -B "$db" -e "$sql" 2>/dev/null) || out=""
  else
    out=$("$bin" --defaults-extra-file="$cnf" -N -B -e "$sql" 2>/dev/null) || out=""
  fi
  rm -f "$cnf"
  printf '%s' "$out"
}

hkz_mysql_ping() {
  local user="$1" pass="$2" host="$3" db="$4"
  if [ -n "$db" ]; then
    hkz_mysql_user_exec "$user" "$pass" "$host" "$db" "SELECT 1;" && return 0
  fi
  hkz_mysql_user_exec "$user" "$pass" "$host" "" "SELECT 1;"
}

hkz_mysql_test_connection() {
  local user="${1:-$MYSQL_USER}" pass="${2:-$MYSQL_PASSWORD}" db="${4:-${MYSQL_DB:-panel}}" host
  [ -n "$user" ] && [ -n "$pass" ] || return 1
  for host in "${3:-}" localhost 127.0.0.1; do
    [ -z "$host" ] && continue
    if hkz_mysql_ping "$user" "$pass" "$host" "$db"; then
      MYSQL_DBHOST_HOST="$host"
      export MYSQL_DBHOST_HOST
      return 0
    fi
    log "[mysql] ping failed user=${user} host=${host} db=${db:-none}"
  done
  return 1
}

hkz_ensure_mariadb_running() {
  systemctl start mariadb 2>/dev/null || systemctl start mysql 2>/dev/null || true
  systemctl enable mariadb 2>/dev/null || systemctl enable mysql 2>/dev/null || true
}

hkz_resolve_php_fpm_env() {
  case "$OS" in
    ubuntu|debian)
      NGINX_AVAIL=/etc/nginx/sites-available
      NGINX_ENABL=/etc/nginx/sites-enabled
      PHP_SOCKET="${PHP_SOCKET:-/run/php/php8.3-fpm.sock}"
      ;;
    rocky|almalinux)
      NGINX_AVAIL=/etc/nginx/conf.d
      NGINX_ENABL=/etc/nginx/conf.d
      PHP_SOCKET="${PHP_SOCKET:-/var/run/php-fpm/pterodactyl.sock}"
      ;;
    *)
      return 1
      ;;
  esac
  export NGINX_AVAIL NGINX_ENABL PHP_SOCKET
}

hkz_install_php_fpm_pool() {
  local pool_dir pool_file tpl
  [ -n "${CONFIGS_DIR:-}" ] && tpl="${CONFIGS_DIR}/php-fpm-pterodactyl.conf"
  [ -f "$tpl" ] || tpl="$(dirname "${BASH_SOURCE[0]}")/../configs/php-fpm-pterodactyl.conf"
  [ -f "$tpl" ] || return 0
  for pool_dir in /etc/php-fpm.d /etc/php/8.3/fpm/pool.d; do
    [ -d "$pool_dir" ] || continue
    pool_file="${pool_dir}/pterodactyl.conf"
    sed -e "s|@WEBUSER@|${WEB_USER}|g" \
      -e "s|@WEBGROUP@|${WEB_GROUP}|g" \
      -e "s|@PHP_SOCKET@|${PHP_SOCKET}|g" "$tpl" >"$pool_file"
    return 0
  done
  return 0
}

hkz_detect_php_socket() {
  local s
  if [ -n "${PHP_SOCKET:-}" ] && [ -S "$PHP_SOCKET" ]; then
    export PHP_SOCKET
    return 0
  fi
  # shellcheck disable=SC2086,SC2068
  for s in \
    /run/php/php*-fpm.sock \
    /var/run/php/php*-fpm.sock \
    /run/php/php-fpm.sock \
    /var/run/php/php-fpm.sock \
    /run/php-fpm/pterodactyl.sock \
    /var/run/php-fpm/pterodactyl.sock \
    /run/php-fpm/www.sock \
    /var/run/php-fpm/www.sock; do
    [ -S "$s" ] || continue
    PHP_SOCKET="$s"
    export PHP_SOCKET
    return 0
  done
  return 1
}

hkz_nginx_sync_php_socket() {
  local conf
  hkz_resolve_php_fpm_env 2>/dev/null || true
  hkz_detect_php_socket 2>/dev/null || return 1
  for conf in \
    "${NGINX_AVAIL:-/etc/nginx/sites-available}/pterodactyl.conf" \
    "${NGINX_ENABL:-/etc/nginx/sites-enabled}/pterodactyl.conf" \
    /etc/nginx/conf.d/pterodactyl.conf; do
    [ -f "$conf" ] || continue
    grep -q 'fastcgi_pass unix:' "$conf" || continue
    sed -i "s|fastcgi_pass unix:[^;]*|fastcgi_pass unix:${PHP_SOCKET}|" "$conf"
  done
  nginx -t >>"${LOG_PATH:-/dev/null}" 2>&1 && systemctl restart nginx >>"${LOG_PATH:-/dev/null}" 2>&1
  return 0
}

hkz_php_fpm_service_units() {
  local u
  for u in php8.4-fpm php8.3-fpm php8.2-fpm php8.1-fpm php-fpm; do
    systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "${u}.service" || continue
    echo "$u"
  done
}

hkz_ensure_php_fpm() {
  local unit started=0
  hkz_resolve_php_fpm_env 2>/dev/null || true
  case "${OS:-}" in
    rocky|almalinux)
      hkz_install_php_fpm_pool
      ;;
  esac
  for unit in $(hkz_php_fpm_service_units) php8.3-fpm php-fpm; do
    [ -n "$unit" ] || continue
    systemctl enable "$unit" 2>/dev/null || true
    if systemctl restart "$unit" 2>/dev/null; then
      started=1
      break
    fi
  done
  [ "$started" = 1 ] || systemctl restart php-fpm 2>/dev/null || true
  sleep 1
  hkz_detect_php_socket || {
    msg_err "$(hkz_t panel_php_fpm_fail)"
    return 1
  }
  case "${OS:-}" in
    ubuntu|debian)
      PHP_SOCKET="$PHP_SOCKET"
      export PHP_SOCKET
      ;;
  esac
  hkz_php_socket_fix_access 2>/dev/null || true
  msg_ok "$(hkz_t panel_php_fpm_ok): ${PHP_SOCKET}"
  return 0
}

hkz_ensure_panel_services() {
  hkz_set_web_user 2>/dev/null || true
  hkz_ensure_mariadb_running
  hkz_ensure_php_fpm || return 1
  systemctl enable nginx 2>/dev/null || true
  systemctl restart nginx 2>/dev/null || true
  systemctl enable --now pteroq 2>/dev/null || true
  systemctl restart pteroq 2>/dev/null || true
  if [ -d "${PANEL_DIR}/storage" ]; then
    chown -R "${WEB_USER}:${WEB_GROUP}" "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache" 2>/dev/null || true
    chmod -R ug+rwx "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache" 2>/dev/null || true
  fi
  return 0
}

hkz_panel_database_tables() {
  [ ! -f "${PANEL_DIR}/artisan" ] && return 1
  msg_info "$(hkz_t db_tables)"
  (
    cd "$PANEL_DIR"
    php artisan cache:table --no-interaction >/dev/null 2>>"$LOG_PATH" || true
    php artisan session:table --no-interaction >/dev/null 2>>"$LOG_PATH" || true
    php artisan queue:table --no-interaction >/dev/null 2>>"$LOG_PATH" || true
    php artisan queue:failed-table --no-interaction >/dev/null 2>>"$LOG_PATH" || true
    php artisan migrate --force --no-interaction
  ) || return 1
  return 0
}

hkz_panel_apply_database_drivers() {
  local env="${PANEL_DIR}/.env" key new_key
  [ ! -f "$env" ] && return 1
  rm -f "${PANEL_DIR}/bootstrap/cache/config.php" 2>/dev/null || true
  if declare -F hkz_panel_ensure_app_key >/dev/null 2>&1; then
    hkz_panel_ensure_app_key || return 1
  else
    key=$(grep -E '^APP_KEY=' "$env" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '"' | tr -d "'")
    key=${key#base64:}
    if [ -z "$key" ] || [ "$key" = "null" ] || [ "$key" = "SomeRandomString" ] || [ "${#key}" -lt 16 ]; then
      sed -i '/^APP_KEY=/d' "$env"
      new_key=$(php -r 'echo "base64:".base64_encode(random_bytes(32));' 2>/dev/null) || return 1
      printf '%s\n' "APP_KEY=${new_key}" >>"$env"
      rm -f "${PANEL_DIR}/bootstrap/cache/config.php" 2>/dev/null || true
    fi
  fi
  hkz_panel_database_tables || return 1
  sed -i 's/^CACHE_DRIVER=.*/CACHE_DRIVER=database/' "$env"
  sed -i 's/^SESSION_DRIVER=.*/SESSION_DRIVER=database/' "$env"
  sed -i 's/^QUEUE_CONNECTION=.*/QUEUE_CONNECTION=database/' "$env"
  sed -i "s/^DB_HOST=.*/DB_HOST=${MYSQL_DBHOST_HOST:-localhost}/" "$env"
  grep -q '^DB_CACHE_TABLE=' "$env" 2>/dev/null || echo 'DB_CACHE_TABLE=cache' >>"$env"
  grep -q '^DB_QUEUE_TABLE=' "$env" 2>/dev/null || echo 'DB_QUEUE_TABLE=jobs' >>"$env"
  (cd "$PANEL_DIR" && php artisan config:clear --no-interaction) || true
  (cd "$PANEL_DIR" && php artisan cache:clear --no-interaction) || true
  return 0
}

hkz_panel_admin_exists() {
  local n
  n=$(hkz_mysql_user_query "$MYSQL_USER" "$MYSQL_PASSWORD" "${MYSQL_DBHOST_HOST:-localhost}" "$MYSQL_DB" \
    "SELECT COUNT(*) FROM users WHERE email='$(hkz_sql_escape "$user_email")';")
  n=${n:-0}
  [ "${n:-0}" -gt 0 ]
}

hkz_panel_mail_log() {
  local env="${PANEL_DIR}/.env"
  [ ! -f "$env" ] && return 1
  if grep -qE '^MAIL_MAILER=' "$env" 2>/dev/null; then
    sed -i 's/^MAIL_MAILER=.*/MAIL_MAILER=log/' "$env"
  elif grep -qE '^MAIL_DRIVER=' "$env" 2>/dev/null; then
    sed -i 's/^MAIL_DRIVER=.*/MAIL_DRIVER=log/' "$env"
  else
    printf '\nMAIL_MAILER=log\n' >>"$env"
  fi
  grep -qE '^MAIL_HOST=' "$env" 2>/dev/null && sed -i 's/^MAIL_HOST=.*/MAIL_HOST=127.0.0.1/' "$env" || true
  grep -qE '^MAIL_PORT=' "$env" 2>/dev/null && sed -i 's/^MAIL_PORT=.*/MAIL_PORT=2525/' "$env" || true
  if [ -f "${PANEL_DIR}/artisan" ]; then
    (cd "$PANEL_DIR" && php artisan config:clear --no-interaction 2>/dev/null) || true
  fi
  return 0
}

hkz_export_panel_env() {
  export FQDN MYSQL_DB MYSQL_USER MYSQL_PASSWORD timezone email
  export user_email user_username user_firstname user_lastname user_password
  export ASSUME_SSL CONFIGURE_LETSENCRYPT CONFIGURE_FIREWALL INSTALL_CONTAINER_DNS INSTALL_HKZ_THEME PANEL_LOCALE
  export PANEL_DIR PANEL_DL_URL WEB_USER WEB_GROUP PHP_SOCKET NGINX_AVAIL NGINX_ENABL ADMIN_SKIPPED
}

hkz_panel_prepare_fresh_database() {
  local dbs users db
  msg_info "$(hkz_t panel_db_fresh)"
  hkz_ensure_mariadb_running 2>/dev/null || true
  dbs=$(hkz_collect_ptero_databases 2>/dev/null || true)
  [ -z "$dbs" ] && [ -n "${MYSQL_DB:-}" ] && dbs="$MYSQL_DB"
  if [ -n "$dbs" ]; then
    msg_info "$(hkz_t db_found): $dbs"
    hkz_drop_databases "$dbs" || true
  elif [ -n "${MYSQL_DB:-}" ]; then
    hkz_mysql_root_exec "DROP DATABASE IF EXISTS \`${MYSQL_DB}\`;" || return 1
  fi
  users=$(hkz_collect_ptero_db_users 2>/dev/null || true)
  [ -n "$users" ] && hkz_drop_db_users "$users" || true
  hkz_cleanup_panel_redis auto || true
  return 0
}

hkz_env_file_val() {
  local file="$1" key="$2" line
  [ -f "$file" ] || return 1
  line=$(grep -E "^${key}=" "$file" 2>/dev/null | tail -1) || return 1
  line=${line#*=}
  line=$(printf '%s' "$line" | sed -e 's/^["'\'']//' -e 's/["'\'']$//')
  printf '%s' "$line"
}

hkz_panel_env_files() {
  local d f seen=""
  hkz_resolve_panel_dir 2>/dev/null || true
  for d in \
    "${PANEL_DIR:-}" \
    /var/www/pterodactyl \
    /var/www/panel \
    /var/www/html/pterodactyl \
    /var/www/html/panel \
    /srv/pterodactyl \
    /opt/pterodactyl; do
    [ -n "$d" ] || continue
    f="${d}/.env"
    [ -f "$f" ] || continue
    case " $seen " in
      *" $f "*) continue ;;
    esac
    seen="$seen $f"
    printf '%s\n' "$f"
  done
}

hkz_mysql_list_schemas() {
  hkz_mysql_root_query "SELECT schema_name FROM information_schema.schemata WHERE schema_name NOT IN ('information_schema','performance_schema','mysql','sys');" 2>/dev/null || true
}

hkz_mysql_root_query() {
  local sql="$1" bin out
  bin=$(hkz_mysql_bin) || return 1
  out=$("$bin" -u root -N -B -e "$sql" 2>/dev/null) && { printf '%s\n' "$out"; return 0; }
  out=$("$bin" -N -B -e "$sql" 2>/dev/null) && { printf '%s\n' "$out"; return 0; }
  if command -v sudo >/dev/null 2>&1; then
    out=$(sudo "$bin" -N -B -e "$sql" 2>/dev/null) && { printf '%s\n' "$out"; return 0; }
  fi
  return 1
}

hkz_mysql_schema_looks_like_panel() {
  local db="$1" n
  [ -n "$db" ] || return 1
  n=$(hkz_mysql_root_query "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${db}' AND table_name IN ('users','servers','eggs','nests','allocations','nodes','locations');" 2>/dev/null | tr -d '[:space:]')
  [ -n "$n" ] && [ "$n" -ge 2 ] 2>/dev/null
}

hkz_collect_ptero_databases() {
  local envf db schemas out="" name
  for envf in $(hkz_panel_env_files); do
    db=$(hkz_env_file_val "$envf" DB_DATABASE 2>/dev/null || true)
    [ -n "$db" ] || continue
    case " $out " in
      *" $db "*) ;;
      *) out="$out $db" ;;
    esac
  done
  for name in panel pterodactyl pterodactyl_panel panel_db ptero paneldb; do
    case " $out " in
      *" $name "*) ;;
      *) out="$out $name" ;;
    esac
  done
  [ -n "${MYSQL_DB:-}" ] && case " $out " in *" $MYSQL_DB "*) ;; *) out="$out $MYSQL_DB" ;; esac
  schemas=$(hkz_mysql_list_schemas 2>/dev/null || true)
  for db in $out; do
    echo "$schemas" | grep -qx "$db" || continue
    printf '%s\n' "$db"
  done
  for db in $schemas; do
    case " $out " in *" $db "*) continue ;; esac
    if echo "$db" | grep -qiE 'ptero|panel'; then
      printf '%s\n' "$db"
      continue
    fi
    hkz_mysql_schema_looks_like_panel "$db" && printf '%s\n' "$db"
  done | awk 'NF && !seen[$0]++'
}

hkz_collect_ptero_db_users() {
  local envf user schemas_users out="" name host_user
  for envf in $(hkz_panel_env_files); do
    user=$(hkz_env_file_val "$envf" DB_USERNAME 2>/dev/null || true)
    [ -n "$user" ] || continue
    case " $out " in
      *" $user "*) ;;
      *) out="$out $user" ;;
    esac
  done
  for name in pterodactyl pterodactyluser panel ptero; do
    case " $out " in
      *" $name "*) ;;
      *) out="$out $name" ;;
    esac
  done
  [ -n "${MYSQL_USER:-}" ] && case " $out " in *" $MYSQL_USER "*) ;; *) out="$out $MYSQL_USER" ;; esac
  [ -n "${MYSQL_DBHOST_USER:-}" ] && case " $out " in *" $MYSQL_DBHOST_USER "*) ;; *) out="$out $MYSQL_DBHOST_USER" ;; esac
  schemas_users=$(hkz_mysql_root_query "SELECT DISTINCT User FROM mysql.user WHERE User NOT IN ('root','mysql','mariadb.sys','debian-sys-maint') AND (User LIKE '%ptero%' OR User LIKE '%panel%');" 2>/dev/null || true)
  for user in $out $schemas_users; do
    [ -n "$user" ] || continue
    host_user=$(hkz_mysql_root_query "SELECT COUNT(*) FROM mysql.user WHERE User='${user}';" 2>/dev/null | tr -d '[:space:]')
    [ "$host_user" = "0" ] && continue
    printf '%s\n' "$user"
  done | awk 'NF && !seen[$0]++'
}

hkz_drop_databases() {
  local db
  for db in "$@"; do
    [ -n "$db" ] || continue
    for db in $db; do
      hkz_rm_log "MariaDB: DROP DATABASE \`${db}\`" 2>/dev/null || log "[mysql] DROP DATABASE ${db}"
      hkz_mysql_root_exec "DROP DATABASE IF EXISTS \`${db}\`;" || true
    done
  done
}

hkz_drop_db_users() {
  local user hosts h
  for user in "$@"; do
    [ -n "$user" ] || continue
    for user in $user; do
      case "$user" in
        root|mysql|mariadb.sys|debian-sys-maint) continue ;;
      esac
      hosts=$(hkz_mysql_root_query "SELECT Host FROM mysql.user WHERE User='${user}';" 2>/dev/null || true)
      [ -z "$hosts" ] && hosts="localhost 127.0.0.1 %"
      for h in $hosts localhost 127.0.0.1 % ::1; do
        [ -n "$h" ] || continue
        hkz_rm_log "MariaDB: DROP USER '${user}'@'${h}'" 2>/dev/null || log "[mysql] DROP USER ${user}@${h}"
        hkz_mysql_root_exec "DROP USER IF EXISTS '${user}'@'${h}';" || true
      done
    done
  done
  hkz_mysql_root_exec "FLUSH PRIVILEGES;" || true
}

hkz_redis_is_present() {
  command -v redis-server >/dev/null 2>&1 && return 0
  command -v redis-cli >/dev/null 2>&1 && return 0
  systemctl list-unit-files 2>/dev/null | grep -qE '^redis(-server)?\.service' && return 0
  systemctl is-active --quiet redis-server 2>/dev/null && return 0
  systemctl is-active --quiet redis 2>/dev/null && return 0
  return 1
}

hkz_panel_used_redis() {
  local envf driver val
  for envf in $(hkz_panel_env_files); do
    for driver in CACHE_DRIVER CACHE_STORE QUEUE_CONNECTION SESSION_DRIVER REDIS_HOST; do
      val=$(hkz_env_file_val "$envf" "$driver" 2>/dev/null || true)
      echo "$val" | grep -qiE 'redis' && return 0
    done
  done
  return 1
}

hkz_cleanup_panel_redis() {
  local mode="${1:-ask}" ans
  hkz_redis_is_present || return 0
  if [ "$mode" = ask ]; then
    echo -en "  $(hkz_t db_drop_redis) "
    read -r ans
    [[ "$ans" =~ ^[Nn] ]] && return 0
  fi
  msg_step "$(hkz_t rm_redis)"
  systemctl disable --now redis-server 2>/dev/null || true
  systemctl disable --now redis 2>/dev/null || true
  if [ "$mode" = auto ] && ! hkz_panel_used_redis; then
    msg_ok "$(hkz_t rm_redis_stop)"
    return 0
  fi
  if command -v apt-get >/dev/null 2>&1 || declare -F hkz_apt_get >/dev/null 2>&1; then
    if declare -F hkz_apt_get >/dev/null 2>&1; then
      hkz_apt_get -y remove --purge redis-server redis redis-tools 2>/dev/null || true
      hkz_apt_get -y autoremove 2>/dev/null || true
    else
      DEBIAN_FRONTEND=noninteractive apt-get -y remove --purge redis-server redis redis-tools 2>/dev/null || true
      DEBIAN_FRONTEND=noninteractive apt-get -y autoremove 2>/dev/null || true
    fi
  elif command -v dnf >/dev/null 2>&1; then
    dnf -y remove redis 2>/dev/null || true
  fi
  rm -rf /etc/redis /var/lib/redis 2>/dev/null || true
  msg_ok "$(hkz_t rm_redis_ok)"
}

hkz_cleanup_panel_nginx_sites() {
  local f
  for f in \
    /etc/nginx/sites-enabled/pterodactyl.conf \
    /etc/nginx/sites-available/pterodactyl.conf \
    /etc/nginx/conf.d/pterodactyl.conf \
    /etc/nginx/sites-enabled/panel.conf \
    /etc/nginx/sites-available/panel.conf \
    /etc/nginx/conf.d/panel.conf; do
    [ -e "$f" ] || continue
    hkz_rm_log "$(hkz_t rm_nginx_site): $f" 2>/dev/null || true
    rm -f "$f" 2>/dev/null || true
  done
  for f in /etc/nginx/sites-enabled/*pterodactyl* /etc/nginx/sites-available/*pterodactyl* \
    /etc/nginx/conf.d/*pterodactyl* /etc/nginx/sites-enabled/*panel* /etc/nginx/sites-available/*panel*; do
    [ -e "$f" ] || continue
    case "$f" in
      *default*) continue ;;
    esac
    hkz_rm_log "$(hkz_t rm_nginx_site): $f" 2>/dev/null || true
    rm -f "$f" 2>/dev/null || true
  done
}

hkz_run_panel_installer() {
  hkz_stop_unattended_upgrades 2>/dev/null || true
  hkz_panel_clear_install_secrets
  hkz_export_panel_env
  hkz_run_installer "$1"
}

hkz_export_wings_env() {
  export WINGS_FQDN WINGS_EMAIL WINGS_CONFIGURE_SSL WINGS_CONFIGURE_FIREWALL WINGS_DBHOST
  export MYSQL_DBHOST_USER MYSQL_DBHOST_PASSWORD MYSQL_DBHOST_HOST WINGS_DEPLOY_CMD INSTALL_MARIADB
  export INSTALL_CONTAINER_DNS
}

hkz_wings_save_env() {
  local f="${HKZ_STAMP_DIR}/wings-install.env"
  hkz_export_wings_env
  mkdir -p "$HKZ_STAMP_DIR"
  umask 077
  {
    printf 'WINGS_FQDN=%q\n' "${WINGS_FQDN:-}"
    printf 'WINGS_EMAIL=%q\n' "${WINGS_EMAIL:-}"
    printf 'WINGS_CONFIGURE_SSL=%q\n' "${WINGS_CONFIGURE_SSL:-false}"
    printf 'WINGS_CONFIGURE_FIREWALL=%q\n' "${WINGS_CONFIGURE_FIREWALL:-false}"
    printf 'WINGS_DBHOST=%q\n' "${WINGS_DBHOST:-false}"
    printf 'WINGS_DEPLOY_CMD=%q\n' "${WINGS_DEPLOY_CMD:-}"
    printf 'MYSQL_DBHOST_USER=%q\n' "${MYSQL_DBHOST_USER:-pterodactyluser}"
    printf 'MYSQL_DBHOST_PASSWORD=%q\n' "${MYSQL_DBHOST_PASSWORD:-}"
    printf 'MYSQL_DBHOST_HOST=%q\n' "${MYSQL_DBHOST_HOST:-127.0.0.1}"
    printf 'INSTALL_MARIADB=%q\n' "${INSTALL_MARIADB:-false}"
    printf 'INSTALL_CONTAINER_DNS=%q\n' "${INSTALL_CONTAINER_DNS:-false}"
  } >"$f"
}

hkz_wings_load_env() {
  local f="${HKZ_STAMP_DIR}/wings-install.env"
  [ -f "$f" ] || return 0
  set -a
  . "$f"
  set +a
  hkz_export_wings_env
}

hkz_run_wings_installer() {
  local script="$1" rc opt="${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}"
  hkz_stop_unattended_upgrades 2>/dev/null || true
  hkz_wings_save_env
  set -o pipefail
  env \
    HKZ_LANG="${HKZ_LANG:-ru}" \
    HKZ_INSTALL_DIR="${opt}" \
    WINGS_FQDN="${WINGS_FQDN:-}" \
    WINGS_EMAIL="${WINGS_EMAIL:-}" \
    WINGS_CONFIGURE_SSL="${WINGS_CONFIGURE_SSL:-false}" \
    WINGS_CONFIGURE_FIREWALL="${WINGS_CONFIGURE_FIREWALL:-false}" \
    WINGS_DBHOST="${WINGS_DBHOST:-false}" \
    WINGS_DEPLOY_CMD="${WINGS_DEPLOY_CMD:-}" \
    MYSQL_DBHOST_USER="${MYSQL_DBHOST_USER:-pterodactyluser}" \
    MYSQL_DBHOST_PASSWORD="${MYSQL_DBHOST_PASSWORD:-}" \
    MYSQL_DBHOST_HOST="${MYSQL_DBHOST_HOST:-127.0.0.1}" \
    INSTALL_MARIADB="${INSTALL_MARIADB:-false}" \
    INSTALL_CONTAINER_DNS="${INSTALL_CONTAINER_DNS:-false}" \
    CONFIGS_DIR="${opt}/configs" \
    EMAIL="${WINGS_EMAIL:-${EMAIL:-}}" \
    bash "$script" 2>&1 | tee -a "$LOG_PATH"
  rc=${PIPESTATUS[0]}
  set +o pipefail
  return "$rc"
}

hkz_run_installer() {
  local script="$1" rc
  set -o pipefail
  env \
    HKZ_LANG="${HKZ_LANG:-ru}" \
    MYSQL_PASSWORD="${MYSQL_PASSWORD:-}" \
    MYSQL_USER="${MYSQL_USER:-}" \
    MYSQL_DB="${MYSQL_DB:-}" \
    MYSQL_DBHOST_HOST="${MYSQL_DBHOST_HOST:-}" \
    user_password="${user_password:-}" \
    user_email="${user_email:-}" \
    user_username="${user_username:-}" \
    user_firstname="${user_firstname:-}" \
    user_lastname="${user_lastname:-}" \
    email="${email:-}" \
    FQDN="${FQDN:-}" \
    timezone="${timezone:-}" \
    ASSUME_SSL="${ASSUME_SSL:-}" \
    CONFIGURE_LETSENCRYPT="${CONFIGURE_LETSENCRYPT:-}" \
    CONFIGURE_FIREWALL="${CONFIGURE_FIREWALL:-}" \
    INSTALL_CONTAINER_DNS="${INSTALL_CONTAINER_DNS:-false}" \
    PANEL_LOCALE="${PANEL_LOCALE:-}" \
    PANEL_DIR="${PANEL_DIR:-}" \
    CONFIGS_DIR="${CONFIGS_DIR:-}" \
    ADMIN_SKIPPED="${ADMIN_SKIPPED:-0}" \
    bash "$script" 2>&1 | tee -a "$LOG_PATH"
  rc=${PIPESTATUS[0]}
  set +o pipefail
  return "$rc"
}

hkz_run_theme_installer() {
  local script="$1" rc
  set -o pipefail
  env \
    HKZ_LANG="${HKZ_LANG:-ru}" \
    HKZ_INSTALL_DIR="${HKZ_INSTALL_DIR:-$HKZ_OPT_DIR}" \
    HKZ_THEME_CMD="${HKZ_THEME_CMD}" \
    HKZ_THEME_ID="${HKZ_THEME_ID}" \
    HKZ_THEME_VERBOSE="${HKZ_THEME_VERBOSE:-1}" \
    HKZ_THEME_FORCE=1 \
    HKZ_THEME_REBUILD="${HKZ_THEME_REBUILD:-1}" \
    PANEL_DIR="${PANEL_DIR}" \
    bash "$script" 2>&1 | tee -a "$LOG_PATH"
  rc=${PIPESTATUS[0]}
  set +o pipefail
  return "$rc"
}

load_config_file() {
  local cfg="${1:-$SCRIPT_DIR/install.conf}"
  if [ -f "$cfg" ]; then
    msg_info "$(hkz_t load_config) $cfg"
    set -a && source "$cfg" && set +a
  fi
}

hkz_sql_escape() {
  printf '%s' "$1" | sed "s/\\\\/\\\\\\\\/g; s/'/''/g"
}

create_db_user() {
  local user="$1" pass="$2" host pass_esc
  pass_esc=$(hkz_sql_escape "$pass")
  hkz_ensure_mariadb_running
  hkz_mysql_root_exec "SELECT 1;" || {
    msg_err "$(hkz_t panel_mysql_root_fail)"
    return 1
  }
  for host in localhost 127.0.0.1; do
    hkz_mysql_root_exec "DROP USER IF EXISTS '${user}'@'${host}';" || true
    hkz_mysql_root_exec "CREATE USER '${user}'@'${host}' IDENTIFIED BY '${pass_esc}';" || return 1
  done
  hkz_mysql_root_exec "FLUSH PRIVILEGES;" || return 1
  return 0
}

create_db() {
  local db="$1" user="$2" host
  hkz_mysql_root_exec "CREATE DATABASE IF NOT EXISTS \`${db}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" || return 1
  for host in localhost 127.0.0.1; do
    hkz_mysql_root_exec "GRANT ALL PRIVILEGES ON \`${db}\`.* TO '${user}'@'${host}';" || return 1
  done
  hkz_mysql_root_exec "FLUSH PRIVILEGES;" || return 1
  return 0
}

grant_db_all() {
  hkz_mysql_root_exec "GRANT ALL PRIVILEGES ON *.* TO '$2'@'${3:-127.0.0.1}' WITH GRANT OPTION;"
  hkz_mysql_root_exec "FLUSH PRIVILEGES;"
}

firewall_allow_ports() {
  case "${OS:-}" in
    ubuntu|debian)
      command -v ufw >/dev/null 2>&1 || return 0
      for p in $1; do
        case "$p" in
          */*) ufw allow "$p" 2>/dev/null || true ;;
          *) ufw allow "${p}/tcp" 2>/dev/null || true ;;
        esac
      done
      ufw reload 2>/dev/null || true
      ;;
    rocky|almalinux)
      command -v firewall-cmd >/dev/null 2>&1 || return 0
      for p in $1; do firewall-cmd --permanent --add-port="${p}/tcp" 2>/dev/null || true; done
      firewall-cmd --reload 2>/dev/null || true
      ;;
  esac
}

install_firewall() {
  case "$OS" in
    ubuntu|debian)
      install_packages ufw
      ufw --force enable
      ;;
    rocky|almalinux)
      install_packages firewalld
      systemctl enable --now firewalld
      ;;
  esac
}

hkz_apt_prefer_ipv4() {
  mkdir -p /etc/apt/apt.conf.d
  printf '%s\n' 'Acquire::ForceIPv4 "true";' >/etc/apt/apt.conf.d/99hkz-force-ipv4
}

hkz_apt_lock_busy() {
  local f p
  for f in \
    /var/lib/dpkg/lock-frontend \
    /var/lib/dpkg/lock \
    /var/lib/apt/lists/lock \
    /var/cache/apt/archives/lock; do
    [ -e "$f" ] || continue
    if command -v fuser >/dev/null 2>&1; then
      fuser "$f" >/dev/null 2>&1 && return 0
    elif command -v lsof >/dev/null 2>&1; then
      lsof "$f" >/dev/null 2>&1 && return 0
    fi
  done
  for p in unattended-upgr unattended-upgrade apt-get apt dpkg; do
    pgrep -x "$p" >/dev/null 2>&1 && return 0
  done
  return 1
}

hkz_stop_unattended_upgrades() {
  case "${OS:-}" in
    ubuntu|debian) ;;
    "")
      [ -f /etc/debian_version ] || return 0
      ;;
    *) return 0 ;;
  esac
  if [ "${HKZ_UNATTENDED_STOPPED:-0}" != 1 ]; then
    msg_info "$(hkz_t apt_stop_unattended)"
  fi
  systemctl stop unattended-upgrades.service 2>/dev/null || true
  systemctl stop unattended-upgrades.timer 2>/dev/null || true
  systemctl stop apt-daily.service 2>/dev/null || true
  systemctl stop apt-daily.timer 2>/dev/null || true
  systemctl stop apt-daily-upgrade.service 2>/dev/null || true
  systemctl stop apt-daily-upgrade.timer 2>/dev/null || true
  pkill -f unattended-upgr 2>/dev/null || true
  sleep 1
  if [ "${HKZ_UNATTENDED_STOPPED:-0}" != 1 ]; then
    export HKZ_UNATTENDED_STOPPED=1
    msg_ok "$(hkz_t apt_stop_unattended_ok)"
  fi
  return 0
}

hkz_wait_apt_lock() {
  case "${OS:-}" in
    ubuntu|debian) ;;
    "")
      [ -f /etc/debian_version ] || return 0
      ;;
    *) return 0 ;;
  esac
  hkz_stop_unattended_upgrades
  local waited=0 max_wait="${HKZ_APT_LOCK_WAIT:-900}" step=5
  if ! hkz_apt_lock_busy; then
    return 0
  fi
  msg_info "$(hkz_t apt_lock_wait)"
  while hkz_apt_lock_busy; do
    if [ "$waited" -ge "$max_wait" ]; then
      msg_err "$(hkz_t apt_lock_timeout)"
      return 1
    fi
    # keep trying to stop in case it respawned
    [ $((waited % 60)) -eq 0 ] && [ "$waited" -gt 0 ] && hkz_stop_unattended_upgrades
    sleep "$step"
    waited=$((waited + step))
    if [ $((waited % 30)) -eq 0 ]; then
      msg_info "$(hkz_t apt_lock_still) (${waited}s)"
    fi
  done
  sleep 2
  msg_ok "$(hkz_t apt_lock_free)"
  return 0
}

hkz_apt_get() {
  local tries=0 max_tries=12 rc
  hkz_wait_apt_lock || return 1
  while true; do
    tries=$((tries + 1))
    set +e
    DEBIAN_FRONTEND=noninteractive apt-get "$@"
    rc=$?
    set -e
    [ "$rc" = 0 ] && return 0
    if [ "$tries" -ge "$max_tries" ]; then
      return "$rc"
    fi
    if hkz_apt_lock_busy; then
      hkz_wait_apt_lock || return 1
      continue
    fi
    sleep $((tries < 4 ? tries * 2 : 8))
    if hkz_apt_lock_busy; then
      hkz_wait_apt_lock || return 1
      continue
    fi
    return "$rc"
  done
}

hkz_apt_sanitize_stale_docker_repo() {
  case "${OS:-}" in
    ubuntu|debian) ;;
    *) return 0 ;;
  esac
  local stale=false
  [ -f /etc/apt/sources.list.d/docker.list ] && stale=true
  [ -f /etc/apt/keyrings/docker.gpg ] && stale=true
  if [ -f /etc/apt/sources.list.d/docker.sources ] && [ ! -s /etc/apt/keyrings/docker.asc ]; then
    stale=true
  fi
  $stale || return 0
  rm -f /etc/apt/sources.list.d/docker.list /etc/apt/sources.list.d/docker.sources
  rm -f /etc/apt/keyrings/docker.gpg /etc/apt/keyrings/docker.asc
}

hkz_docker_apt_repo() {
  local distro="${1:-${OS:-}}"
  [ -n "$distro" ] || detect_os
  case "$distro" in
    ubuntu|debian) ;;
    *) msg_err "docker apt: unsupported OS ${distro}"; return 1 ;;
  esac
  hkz_apt_prefer_ipv4
  hkz_apt_sanitize_stale_docker_repo
  command -v curl >/dev/null || hkz_apt_get install -y ca-certificates curl gnupg
  install -m 0755 -d /etc/apt/keyrings
  rm -f /etc/apt/sources.list.d/docker.list /etc/apt/sources.list.d/docker.sources
  rm -f /etc/apt/keyrings/docker.gpg /etc/apt/keyrings/docker.asc
  curl -fsSL "https://download.docker.com/linux/${distro}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  . /etc/os-release
  local suite="${VERSION_CODENAME:-$(lsb_release -cs 2>/dev/null || true)}"
  [ -n "$suite" ] || suite="$(lsb_release -cs)"
  tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/${distro}
Suites: ${suite}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
}

update_repos() {
  case "$OS" in
    ubuntu|debian)
      hkz_apt_sanitize_stale_docker_repo
      hkz_apt_get update -y "${@}"
      ;;
    rocky|almalinux) true ;;
  esac
}

hkz_system_upgrade() {
  [ -z "${OS:-}" ] && detect_os 2>/dev/null || true
  msg_step "$(hkz_t sys_upgrade 2>/dev/null || echo 'apt update')"
  case "${OS:-}" in
    ubuntu|debian)
      export DEBIAN_FRONTEND=noninteractive
      update_repos || true
      ;;
    rocky|almalinux)
      dnf -y makecache || true
      ;;
    *)
      msg_warn "$(hkz_t sys_upgrade_skip 2>/dev/null || echo 'apt update skipped')"
      return 0
      ;;
  esac
  msg_ok "$(hkz_t sys_upgrade_ok 2>/dev/null || echo 'apt update done')"
  return 0
}

install_packages() {
  case "$OS" in
    ubuntu|debian) hkz_apt_get -y install "$@" ;;
    rocky|almalinux) dnf -y install "$@" ;;
    *) msg_err "$(hkz_t err_os_packages) ${OS:-?}"; return 1 ;;
  esac
}

detect_os() {
  if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS=$(echo "$ID" | tr '[:upper:]' '[:lower:]')
    OS_VER=$VERSION_ID
  else
    msg_err "$(hkz_t err_os_detect)"
    exit 1
  fi
  OS_VER_MAJOR=$(echo "$OS_VER" | cut -d. -f1)
  CPU_ARCHITECTURE=$(uname -m)
  case "$CPU_ARCHITECTURE" in
    x86_64) ARCH=amd64 ;;
    aarch64|arm64) ARCH=arm64 ;;
    *) msg_err "$(hkz_t err_arch)"; exit 1 ;;
  esac
  SUPPORTED=false
  case "$OS" in
    ubuntu)
      [[ "$OS_VER_MAJOR" == "22" || "$OS_VER_MAJOR" == "24" || "$OS_VER_MAJOR" == "26" ]] && SUPPORTED=true
      export DEBIAN_FRONTEND=noninteractive
      ;;
    debian)
      [[ "$OS_VER_MAJOR" -ge 11 && "$OS_VER_MAJOR" -le 13 ]] && SUPPORTED=true
      export DEBIAN_FRONTEND=noninteractive
      ;;
    rocky|almalinux)
      [[ "$OS_VER_MAJOR" == "8" || "$OS_VER_MAJOR" == "9" ]] && SUPPORTED=true
      ;;
  esac
  [ "$SUPPORTED" = true ] || { msg_err "$(hkz_t err_os_unsupported) $OS $OS_VER"; exit 1; }
  export OS OS_VER OS_VER_MAJOR CPU_ARCHITECTURE ARCH SUPPORTED
}

check_virt() {
  if command -v virt-what >/dev/null 2>&1; then
    local v
    v=$(virt-what 2>/dev/null | head -1)
    [ -n "$v" ] && msg_warn "$(hkz_t warn_virt) $v"
  fi
}
