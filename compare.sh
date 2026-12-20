#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if (( EUID != 0 )); then
    printf 'Run with sudo: sudo ./compare.sh\n' >&2
    exit 1
fi

workdir=$(mktemp -d)
tracer_pid=
poll_pid=
generator_pid=
cleanup() {
    local pid
    for pid in "$generator_pid" "$poll_pid" "$tracer_pid"; do
        if [[ -n $pid ]]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
    rm -rf -- "$workdir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkfifo "$workdir/start"
(
    read -r start < "$workdir/start"
    deadline=$((10#${EPOCHREALTIME/./} + 4500000))
    generated=0
    while (( 10#${EPOCHREALTIME/./} < deadline )); do
        /bin/true
        /bin/true
        /bin/true
        /bin/sleep 0.18
        generated=$((generated + 4))
    done
    printf '%d\n' "$generated"
) > "$workdir/generated" &
generator_pid=$!

printf 'Linux kernel: %s\n' "$(uname -r)"
printf 'bpftrace: %s\n' "$(bpftrace --version)"
printf 'Window: 8 s, ps polling pause: 100 ms\n'
printf 'Workload: 3 x true + 1 x sleep 0.18, parent PID %s\n\n' "$generator_pid"

: > "$workdir/trace"
bpftrace -q -B line -e 'tracepoint:sched:sched_process_fork /pid == $1/ { @forks = count(); } interval:ms:100 /@ready == 0/ { @ready = 1; printf("ready\n"); } interval:s:8 { exit(); } END { clear(@ready); }' "$generator_pid" > "$workdir/trace" &
tracer_pid=$!

# The first timer tick confirms that bpftrace has attached its probes.
for (( attempt = 0; attempt < 50; attempt++ )); do
    if read -r status < "$workdir/trace" && [[ $status == ready ]]; then
        break
    fi
    if ! kill -0 "$tracer_pid" 2>/dev/null; then
        break
    fi
    sleep 0.1
done
if [[ ${status:-} != ready ]]; then
    printf 'bpftrace failed to start.\n' >&2
    exit 1
fi

./poll-ps.sh 8 "$generator_pid" > "$workdir/poll" &
poll_pid=$!
sleep 0.2
printf 'start\n' > "$workdir/start"

wait "$generator_pid"
generator_pid=
wait "$tracer_pid"
tracer_pid=
wait "$poll_pid"
poll_pid=

read -r generated < "$workdir/generated"
read -r seen < "$workdir/poll"
traced=$(awk '$1 == "@forks:" { print $2 }' "$workdir/trace")

printf 'Generated processes  %6d\n' "$generated"
printf 'Seen by ps           %6d\n' "$seen"
printf 'Seen by bpftrace     %6d\n' "${traced:-0}"
if [[ $traced != "$generated" ]] || (( generated == 0 || seen > generated )); then
    printf 'Invalid run: counts do not match the controlled workload.\n' >&2
    exit 1
fi
awk -v seen="$seen" -v traced="$traced" 'BEGIN {
    printf "Missed by ps         %6d (%.1f%%)\n", traced-seen, 100*(traced-seen)/traced
}'
