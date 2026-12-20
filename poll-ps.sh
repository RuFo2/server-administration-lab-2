#!/usr/bin/env bash
set -euo pipefail

seconds=${1:-8}
parent=${2:-}
if (( $# > 2 )) || [[ ! $seconds =~ ^[1-9][0-9]{0,2}$ ]] ||
    [[ -n $parent && ! $parent =~ ^[1-9][0-9]*$ ]]; then
    printf 'Usage: %s [seconds] [parent_pid]\n' "$0" >&2
    exit 2
fi

# EPOCHREALTIME is available in Bash 5. Treat it as microseconds.
deadline=$((10#${EPOCHREALTIME/./} + seconds * 1000000))
while (( 10#${EPOCHREALTIME/./} < deadline )); do
    ps -ww -eo pid=,ppid=,stat=,args=
    sleep 0.1
done | awk -v parent="$parent" '
    ($4 !~ /^\[/ || $3 ~ /^Z/) && (parent == "" || $2 == parent) && !seen[$1]++ { count++ }
    END { print count + 0 }
'
