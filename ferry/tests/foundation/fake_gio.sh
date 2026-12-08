#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for GIO's "gio" in the NetFS test (FERRY_NETFS_GIO): "mount"
# remembers the share in $FERRY_FAKE_GIO_DIR, writing what it was given to
# its log, and "info" gives the folder of a share it mounted. A host named
# badhost can't be reached, and the password "wrong" is refused.
dir=${FERRY_FAKE_GIO_DIR:?}
cmd=$1; shift
case $cmd in
info)
    uri=$1
    if grep -qxF "$uri" "$dir/mounted" 2>/dev/null; then
        host=$(echo "$uri" | sed 's|^[a-z]*://\([^@/]*@\)\{0,1\}\([^/]*\)/\{0,1\}\(.*\)$|\2|')
        share=$(echo "$uri" | sed 's|^[a-z]*://[^/]*/\{0,1\}||')
        echo "display name: $share on $host"
        echo "local path: $dir/gvfs/smb-share:server=$host,share=$share"
        exit 0
    fi
    echo "gio: $uri: The specified location is not mounted" >&2
    exit 2 ;;
mount)
    anon=; [ "$1" = --anonymous ] && { anon=" (anonymous)"; shift; }
    uri=$1
    IFS= read -r user; IFS= read -r domain; IFS= read -r password
    echo "mount $uri$anon user=$user password=$password" >> "$dir/log"
    case $uri in
    *badhost*) echo "gio: $uri: Failed to mount Windows share: Connection refused" >&2; exit 2 ;;
    esac
    if [ "$password" = wrong ]; then
        echo "gio: $uri: Failed to mount Windows share: Permission denied" >&2; exit 2
    fi
    plain=$(echo "$uri" | sed 's|://[^@/]*@|://|')
    echo "$plain" >> "$dir/mounted"
    host=$(echo "$plain" | sed 's|^[a-z]*://\([^/]*\).*|\1|')
    share=$(echo "$plain" | sed 's|^[a-z]*://[^/]*/\{0,1\}||')
    mkdir -p "$dir/gvfs/smb-share:server=$host,share=$share"
    exit 0 ;;
esac
exit 1
