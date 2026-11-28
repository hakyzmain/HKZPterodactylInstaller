#!/bin/bash
set +e

hkz_apply_one() {
  local id="$1"
  [ -n "$id" ] || return 0
  docker exec -u 0 "$id" sh -c \
    'printf "nameserver 1.1.1.1\nnameserver 8.8.8.8\nnameserver 9.9.9.9\n" > /etc/resolv.conf' \
    2>/dev/null || true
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
