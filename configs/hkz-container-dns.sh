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

hkz_apply_all

docker events --filter 'event=start' --format '{{.ID}}' 2>/dev/null | while read -r id; do
  nets=$(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$id" 2>/dev/null || true)
  case " $nets " in
    *" pterodactyl_nw "*)
      sleep 1
      hkz_apply_one "$id"
      ;;
  esac
done
