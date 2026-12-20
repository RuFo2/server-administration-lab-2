FROM ubuntu:24.04

RUN apt-get update \
    && apt-get install -y --no-install-recommends bpftrace procps \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /lab
COPY --chmod=755 compare.sh poll-ps.sh ./

ENTRYPOINT ["sh", "-ec", "mountpoint -q /sys/kernel/tracing || mount -t tracefs tracefs /sys/kernel/tracing; exec \"$@\"", "--"]
CMD ["./compare.sh"]
