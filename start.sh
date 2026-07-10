#!/bin/bash
set -euo pipefail

export RUNNER_ALLOW_RUNASROOT=1

RUNNER_DIR="/actions-runner"
TASK_INDEX=${TASK_INDEX:-0}

# Blaxel VMs are IPv6-only and reach IPv4 through NAT64. Give Docker
# containers IPv6 egress and masquerade bridge traffic through the VM.
setup_docker_ipv6() {
  echo "Allowing IPv6 forwarding via sysctl"
  sysctl -w net.ipv6.conf.default.forwarding=1
  sysctl -w net.ipv6.conf.all.forwarding=1

  echo "Configuring IPv6 for Docker"
  mkdir -p /etc/docker
  cat > /etc/docker/daemon.json <<EOF
{
  "ipv6": true,
  "ip6tables": true,
  "fixed-cidr-v6": "2001:db8:1::/64",
  "default-network-opts": {
    "bridge": {
      "com.docker.network.enable_ipv6": "true"
    }
  }
}
EOF

  if ! ip6tables -t nat -C POSTROUTING -s 2001:db8:1::/64 ! -o docker0 -j MASQUERADE 2>/dev/null; then
    ip6tables -t nat -A POSTROUTING -s 2001:db8:1::/64 ! -o docker0 -j MASQUERADE || true
  fi
}

start_docker() {
  if ! command -v dockerd &>/dev/null; then
    echo "ERROR: dockerd is not installed"
    return 1
  fi

  local fs_type="unknown"
  local fs_size="unknown"
  if mountpoint -q /var/lib/docker 2>/dev/null; then
    read -r fs_type fs_size < <(df -hT /var/lib/docker | awk 'NR == 2 {print $2, $3}')
  fi

  if [ "${fs_type}" = "ext4" ] || [ "${fs_type}" = "xfs" ]; then
    STORAGE_DRIVER="overlay2"
    echo "Docker storage: ${fs_type} ${fs_size} -> overlay2"
  else
    STORAGE_DRIVER="vfs"
    echo "Docker storage: ${fs_type} ${fs_size} -> vfs"
  fi

  setup_docker_ipv6

  dockerd --storage-driver="${STORAGE_DRIVER}" &>/var/log/dockerd.log &
  DOCKERD_PID=$!

  for _ in $(seq 1 30); do
    docker info &>/dev/null && break
    if ! kill -0 "${DOCKERD_PID}" 2>/dev/null; then
      echo "ERROR: dockerd died unexpectedly"
      tail -20 /var/log/dockerd.log 2>/dev/null
      return 1
    fi
    sleep 1
  done

  if docker info &>/dev/null; then
    echo "Docker ready (${STORAGE_DRIVER})"
  else
    echo "ERROR: dockerd failed to start"
    tail -20 /var/log/dockerd.log 2>/dev/null
    return 1
  fi
}

start_docker

if [ -n "${BL_EXECUTION_DATA_URL:-}" ]; then
  echo "Fetching task data from Blaxel..."
  TASK_DATA=$(curl --fail --silent --show-error \
    --retry 3 --retry-all-errors \
    --connect-timeout 10 --max-time 30 \
    "${BL_EXECUTION_DATA_URL}")
  JIT_CONFIG=$(echo "${TASK_DATA}" | jq -r ".tasks[${TASK_INDEX}].JIT_CONFIG")
fi

unset BL_EXECUTION_DATA_URL TASK_DATA

if [ -z "${JIT_CONFIG:-}" ] || [ "${JIT_CONFIG}" = "null" ]; then
  echo "ERROR: JIT_CONFIG not found in task data"
  exit 1
fi

cd "${RUNNER_DIR}"
echo "Starting GitHub Actions runner in JIT mode..."
jit_config=${JIT_CONFIG}
unset JIT_CONFIG
exec ./run.sh --jitconfig "${jit_config}"
