#!/usr/bin/env bash
set -euo pipefail

# VM health check script for Ubuntu VMs
# Usage: vm_health_check.sh [explain]
# If any of CPU, Memory, or Disk usage is greater than 60% the VM is considered NOT HEALTHY.

THRESHOLD=60.0
EXPLAIN=false
if [[ ${1:-} == "explain" ]]; then
  EXPLAIN=true
fi

# Get CPU usage percentage (average over 1 second sample)
get_cpu_usage() {
  local cpu_line user nice system idle iowait irq softirq steal guest guest_nice
  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  local total1=$((user + nice + system + idle + iowait + irq + softirq + steal))
  local idle1=$((idle + iowait))
  sleep 1
  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  local total2=$((user + nice + system + idle + iowait + irq + softirq + steal))
  local idle2=$((idle + iowait))
  local total=$((total2 - total1))
  local idle_delta=$((idle2 - idle1))
  if [[ $total -le 0 ]]; then
    echo "0.0"
    return
  fi
  awk -v t="${total}" -v i="${idle_delta}" 'BEGIN { printf "%.1f", 100*(1 - i/t) }'
}

# Get memory usage percentage using MemAvailable (Ubuntu)
get_mem_usage() {
  local mem_total mem_available used
  mem_total=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
  mem_available=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
  if [[ -z "$mem_total" || -z "$mem_available" || $mem_total -le 0 ]]; then
    echo "0.0"
    return
  fi
  used=$((mem_total - mem_available))
  awk -v u="${used}" -v t="${mem_total}" 'BEGIN { printf "%.1f", u/t*100 }'
}

# Get root (/) disk usage percentage
get_disk_usage() {
  # Use POSIX df output and parse the percentage for root (/)
  df -P / 2>/dev/null | awk 'NR==2 {gsub(/%/, "", $5); printf "%.1f", $5 }' || echo "0.0"
}

cpu=$(get_cpu_usage)
mem=$(get_mem_usage)
disk=$(get_disk_usage)

# Determine health: NOT HEALTHY if any metric > THRESHOLD
is_unhealthy=false
if awk -v v="$cpu" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
  is_unhealthy=true
fi
if awk -v v="$mem" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
  is_unhealthy=true
fi
if awk -v v="$disk" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
  is_unhealthy=true
fi

if $is_unhealthy; then
  echo "HEALTH STATUS: NOT HEALTHY"
else
  echo "HEALTH STATUS: HEALTHY"
fi

if $EXPLAIN; then
  echo "Details:\n  CPU Usage: ${cpu}%\n  Memory Usage: ${mem}%\n  Disk Usage: ${disk}%\n  Threshold: ${THRESHOLD}%"
  if $is_unhealthy; then
    echo "Reason(s):"
    if awk -v v="$cpu" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
      echo "  - CPU usage (${cpu}%) > ${THRESHOLD}%"
    fi
    if awk -v v="$mem" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
      echo "  - Memory usage (${mem}%) > ${THRESHOLD}%"
    fi
    if awk -v v="$disk" -v t="$THRESHOLD" 'BEGIN{ if (v>t) exit 0; exit 1 }'; then
      echo "  - Disk usage (${disk}%) > ${THRESHOLD}%"
    fi
  else
    echo "All monitored metrics are at or below the ${THRESHOLD}% threshold."
  fi
fi

# Exit codes: 0 = healthy, 2 = not healthy
if $is_unhealthy; then
  exit 2
else
  exit 0
fi
