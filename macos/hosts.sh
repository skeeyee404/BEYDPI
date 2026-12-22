#!/bin/sh
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
action=$1
owner=$2
shift 2
file=/private/etc/hosts
case "$owner" in ''|*[!0-9]*) exit 2;; esac
write_hosts() (
    tmp=$(mktemp "$file.beydpi.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    /bin/cp -p "$file" "$tmp"
    if [ "$action" = stop ]; then
        sed "/ # BEYDPI-MAC $owner\$/d" "$file" > "$tmp"
    else
        sed '/ # BEYDPI-MAC [0-9][0-9]*$/d' "$file" > "$tmp"
    fi
    if [ "$action" = start ]; then
        for name in "$@"; do
            case "$name" in ''|*[!a-z0-9.-]*) exit 2;; esac
            printf '127.0.0.1\t%s # BEYDPI-MAC %s\n' "$name" "$owner" >> "$tmp"
        done
    fi
    mv -f "$tmp" "$file"
    dscacheutil -flushcache || true
    killall -HUP mDNSResponder || true
)
case "$action" in
    start)
        kill -0 "$owner"
        write_hosts "$@"
        (
            trap '' HUP
            while kill -0 "$owner" 2>/dev/null; do sleep 1; done
            action=stop
            write_hosts
        ) </dev/null >/dev/null 2>&1 &
        ;;
    clean) write_hosts ;;
    *) exit 2 ;;
esac
