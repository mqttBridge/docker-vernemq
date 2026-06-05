# ============================================================
# Stage 1 – Build VerneMQ 2.1.2 from source (Apache 2.0)
# ============================================================
FROM erlang:26-slim AS builder

ARG VERNEMQ_VERSION=2.1.2

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        git make gcc g++ \
        libssl-dev libsnappy-dev \
        curl ca-certificates && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /build

RUN git clone --depth 1 --branch ${VERNEMQ_VERSION} \
        https://github.com/vernemq/vernemq.git . && \
    make rel

# ============================================================
# Stage 2 – Runtime
# ============================================================
FROM debian:bookworm-slim

RUN apt-get update && \
    apt-get -y install bash procps openssl iproute2 curl jq libsnappy-dev net-tools nano && \
    rm -rf /var/lib/apt/lists/* && \
    addgroup --gid 10000 vernemq && \
    adduser --uid 10000 --system --ingroup vernemq --home /vernemq --disabled-password vernemq

WORKDIR /vernemq

# ── Static env defaults ────────────────────────────────────────────────────────
# These become vernemq.conf entries via vernemq.sh at container start.
# Pod-specific values (nodename, distributed_cookie) are NOT set here —
# they are injected at runtime via Helm values / K8s env vars.
ENV DOCKER_VERNEMQ_KUBERNETES_LABEL_SELECTOR="app=vernemq" \
    DOCKER_VERNEMQ_LOG__CONSOLE=console \
    DOCKER_VERNEMQ_LOG__CONSOLE__LEVEL=info \
    DOCKER_VERNEMQ_ALLOW_ANONYMOUS=on \
    DOCKER_VERNEMQ_LISTENER__NR_OF_ACCEPTORS=100 \
    DOCKER_VERNEMQ_LISTENER__TCP__DEFAULT="0.0.0.0:1883" \
    DOCKER_VERNEMQ_PERSISTENT_CLIENT_EXPIRATION=52w \
    DOCKER_VERNEMQ_MAX_INFLIGHT_MESSAGES=2 \
    DOCKER_VERNEMQ_MAX_ONLINE_MESSAGES=600000 \
    DOCKER_VERNEMQ_MAX_OFFLINE_MESSAGES=400000 \
    DOCKER_VERNEMQ_SHARED_SUBSCRIPTION_POLICY=random \
    PATH="/vernemq/bin:$PATH" \
    VERNEMQ_VERSION="2.1.2"

# Scripts from docker-vernemq repo (Apache 2.0)
COPY --chown=10000:10000 bin/vernemq.sh /usr/sbin/start_vernemq
COPY --chown=10000:10000 bin/join_cluster.sh /usr/sbin/join_cluster
COPY --chown=10000:10000 files/vm.args /vernemq/etc/vm.args

# Copy the self-contained release built in Stage 1
COPY --from=builder --chown=10000:10000 \
    /build/_build/default/rel/vernemq /vernemq

RUN chown -R 10000:10000 /vernemq && \
    ln -s /vernemq/etc /etc/vernemq && \
    ln -s /vernemq/data /var/lib/vernemq && \
    ln -s /vernemq/log /var/log/vernemq

# Ports
# 1883  MQTT
# 8883  MQTT/SSL
# 8080  MQTT WebSockets
# 44053 VerneMQ Message Distribution
# 4369  EPMD - Erlang Port Mapper Daemon
# 8888  Health, API, Prometheus Metrics
# 9100-9109  Distributed Erlang Port Range
EXPOSE 1883 8883 8080 44053 4369 8888 \
       9100 9101 9102 9103 9104 9105 9106 9107 9108 9109

VOLUME ["/vernemq/log", "/vernemq/data", "/vernemq/etc"]

HEALTHCHECK CMD vernemq ping | grep -q pong

USER vernemq
CMD ["start_vernemq"]
