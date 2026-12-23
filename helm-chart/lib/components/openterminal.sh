#!/bin/bash

# ============================================================================
# OPENTERMINAL.SH - Open Terminal Component Configuration
# ============================================================================
# Open Terminal gives the AI (and users) a real shell, a file browser and code
# execution inside OpenWebUI. Lair deploys it in built-in multi-user mode:
# one Linux account and home per OpenWebUI user, inside ONE shared container.
# This separates workspaces but is NOT a security boundary between users.

# Clamp an integer between a minimum and a maximum
clamp_open_terminal_value() {
  local value=$1 min=$2 max=$3
  [ "$value" -lt "$min" ] && value=$min
  [ "$value" -gt "$max" ] && value=$max
  echo "$value"
}

# Apply platform defaults (only for values not set by the config file).
# DGX Spark: fixed values validated on the hardware.
# Other platforms (typically OVHcloud VPS, 8-24 GB RAM, 75-200 GB disk):
# sized on the detected machine so the terminal never takes a large share.
set_open_terminal_platform_defaults() {
  local total_mem_mb=${TOTAL_MEMORY_MB:-0}
  local total_cpu=${TOTAL_CPU:-0}
  local storage_gb=${CLUSTER_AVAILABLE_STORAGE_GB:-0}
  total_cpu=${total_cpu%%.*}
  storage_gb=${storage_gb%%.*}

  if [ "${IS_DGX_SPARK:-n}" = "y" ]; then
    # Unified memory: the terminal takes RAM from the models, keep it bounded
    CPU_OPEN_TERMINAL_REQ=${CPU_OPEN_TERMINAL_REQ_OVERRIDE:-1000}
    CPU_OPEN_TERMINAL=${CPU_OPEN_TERMINAL_OVERRIDE:-8000}
    MEM_OPEN_TERMINAL_REQ=${MEM_OPEN_TERMINAL_REQ_OVERRIDE:-2048}
    MEM_OPEN_TERMINAL=${MEM_OPEN_TERMINAL_OVERRIDE:-16384}
    OPEN_TERMINAL_EPHEMERAL_REQ="1Gi"
    OPEN_TERMINAL_EPHEMERAL_LIMIT="20Gi"
    OPEN_TERMINAL_MAX_SESSIONS=${OPEN_TERMINAL_MAX_SESSIONS:-64}
    OPEN_TERMINAL_STORAGE_GB=${OPEN_TERMINAL_STORAGE_GB:-50}
  else
    local mem_limit=$MEM_OPEN_TERMINAL cpu_limit=$CPU_OPEN_TERMINAL storage=10
    # RAM limit: 25% of the machine, between 2 GiB and 8 GiB
    if [ "$total_mem_mb" -gt 0 ] 2>/dev/null; then
      mem_limit=$(clamp_open_terminal_value $((total_mem_mb * 25 / 100 / 256 * 256)) 2048 8192)
    fi
    # CPU limit: half of the cores, between 1 and 4
    if [ "$total_cpu" -gt 0 ] 2>/dev/null; then
      cpu_limit=$(clamp_open_terminal_value $((total_cpu * 500)) 1000 4000)
    fi
    # Home folders: 10% of the storage available to Lair, between 5 and 50 GB
    if [ "$storage_gb" -gt 0 ] 2>/dev/null; then
      storage=$(clamp_open_terminal_value $((storage_gb * 10 / 100)) 5 50)
    fi
    # Small request: fits nodes with little CPU left (the limit allows bursts)
    CPU_OPEN_TERMINAL_REQ=${CPU_OPEN_TERMINAL_REQ_OVERRIDE:-100}
    CPU_OPEN_TERMINAL=${CPU_OPEN_TERMINAL_OVERRIDE:-$cpu_limit}
    MEM_OPEN_TERMINAL_REQ=${MEM_OPEN_TERMINAL_REQ_OVERRIDE:-512}
    MEM_OPEN_TERMINAL=${MEM_OPEN_TERMINAL_OVERRIDE:-$mem_limit}
    OPEN_TERMINAL_EPHEMERAL_REQ="512Mi"
    OPEN_TERMINAL_EPHEMERAL_LIMIT="5Gi"
    # About 8 sessions per GiB of the RAM limit, between 16 and 64
    OPEN_TERMINAL_MAX_SESSIONS=${OPEN_TERMINAL_MAX_SESSIONS:-$(clamp_open_terminal_value $((MEM_OPEN_TERMINAL / 1024 * 8)) 16 64)}
    OPEN_TERMINAL_STORAGE_GB=${OPEN_TERMINAL_STORAGE_GB:-$storage}
  fi
  OPEN_TERMINAL_STORAGE_SIZE="${OPEN_TERMINAL_STORAGE_GB}Gi"
  OPEN_TERMINAL_BLOCK_PUBLIC_IP=${OPEN_TERMINAL_BLOCK_PUBLIC_IP:-true}
}

# Public IP to block in the terminal's egress policy (IPv4 only, else empty)
open_terminal_blocked_public_ip() {
  if [ "${OPEN_TERMINAL_BLOCK_PUBLIC_IP:-true}" = "true" ] \
     && [[ "${PUBLIC_IP:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "$PUBLIC_IP"
  fi
}

# Disable the component and reset its values
disable_open_terminal() {
  ENABLE_OPEN_TERMINAL="n"
  OPEN_TERMINAL_ENABLED=false
  OPEN_TERMINAL_STORAGE_SIZE=""
  OPEN_TERMINAL_STORAGE_GB=0
}

show_open_terminal_warnings() {
  echo -e "${YELLOW}⚠️  Multi-user mode separates workspaces but is NOT a security boundary:${NC}"
  echo -e "${YELLOW}   all users share one container (processes, CPU/RAM, network) and a${NC}"
  echo -e "${YELLOW}   determined user can become root inside it. Enable it only when all${NC}"
  echo -e "${YELLOW}   users are trusted at the same level.${NC}"
  if [ "${TOTAL_MEMORY_MB:-0}" -gt 0 ] 2>/dev/null && [ "${TOTAL_MEMORY_MB:-0}" -lt 7168 ]; then
    echo -e "${YELLOW}⚠️  Less than 8 GB of RAM detected: Open Terminal is not recommended${NC}"
    echo -e "${YELLOW}   (the image alone is ~4 GB of disk and the rest of Lair needs the memory).${NC}"
  fi
  if [ "${IS_JETSON:-n}" = "y" ]; then
    echo -e "${YELLOW}⚠️  Jetson uses Flannel, which does NOT enforce NetworkPolicies:${NC}"
    echo -e "${YELLOW}   users' shells could reach PostgreSQL, Redis, MinIO and Ollama.${NC}"
    echo -e "${YELLOW}   The image is also ~4 GB.${NC}"
  fi
}

# Configure Open Terminal (interactive mode)
configure_openterminal() {
  echo ""
  echo -e "${GREEN}💻 Open Terminal Configuration${NC}"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "Open Terminal gives the AI a real shell inside OpenWebUI: run code, manage"
  echo "files, build documents. Each OpenWebUI user gets a private home folder."
  echo ""
  show_open_terminal_warnings
  echo ""

  local default_enable="n"
  [ "${IS_DGX_SPARK:-n}" = "y" ] && default_enable="y"

  read -r -p "💻 Enable Open Terminal? (y/n) [default: ${default_enable}]: " ENABLE_OPEN_TERMINAL
  ENABLE_OPEN_TERMINAL=${ENABLE_OPEN_TERMINAL:-$default_enable}

  if [[ "$ENABLE_OPEN_TERMINAL" != "y" && "$ENABLE_OPEN_TERMINAL" != "Y" ]]; then
    echo "❌ Open Terminal disabled"
    disable_open_terminal
    return 0
  fi
  ENABLE_OPEN_TERMINAL="y"

  # Defaults sized on this machine, then let the user adjust them
  OPEN_TERMINAL_STORAGE_GB=""
  set_open_terminal_platform_defaults

  # Storage for the home directories of all users
  ask_storage_gb "Open Terminal home directories" "$OPEN_TERMINAL_STORAGE_GB" "OPEN_TERMINAL_STORAGE_SIZE"
  OPEN_TERMINAL_STORAGE_GB=${OPEN_TERMINAL_STORAGE_SIZE%Gi}

  # Memory limit (shared by all users)
  local default_mem_gb=$((MEM_OPEN_TERMINAL / 1024))
  local mem_input
  read -r -p "🧠 Memory limit shared by all terminal users, in GB [default: ${default_mem_gb}]: " mem_input
  mem_input=${mem_input:-$default_mem_gb}
  if [[ "$mem_input" =~ ^[0-9]+$ ]] && [ "$mem_input" -ge 2 ]; then
    MEM_OPEN_TERMINAL=$((mem_input * 1024))
  else
    echo "⚠️  Invalid value, using ${default_mem_gb}GB"
  fi

  OPEN_TERMINAL_ENABLED=true
  echo "✅ Open Terminal enabled: ${OPEN_TERMINAL_STORAGE_GB}GB storage, $((MEM_OPEN_TERMINAL / 1024))GB RAM limit"
  echo "   🔗 Internal URL: http://lair-open-terminal.lair.svc.cluster.local:8000"
  echo "   🔑 API key: generated automatically (Secret open-terminal-key)"
  if [ -n "$(open_terminal_blocked_public_ip)" ]; then
    echo "   🛡️  This server's public IP ($(open_terminal_blocked_public_ip)) is blocked for terminal shells"
    echo "      (set components.open_terminal.block_public_ip: false to allow it)"
  fi
}

# Configure Open Terminal (non-interactive mode for config files)
configure_openterminal_non_interactive() {
  echo ""
  echo -e "${GREEN}💻 Open Terminal Configuration${NC}"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

  if [[ "$ENABLE_OPEN_TERMINAL" != "y" && "$ENABLE_OPEN_TERMINAL" != "Y" ]]; then
    echo "❌ Open Terminal: Disabled"
    disable_open_terminal
    return 0
  fi

  set_open_terminal_platform_defaults
  OPEN_TERMINAL_ENABLED=true
  echo "💻 Open Terminal: Enabled (multi-user)"
  echo "   💾 Storage: ${OPEN_TERMINAL_STORAGE_GB}GB"
  echo "   🧠 Resources: ${CPU_OPEN_TERMINAL_REQ}m/${CPU_OPEN_TERMINAL}m CPU, ${MEM_OPEN_TERMINAL_REQ}Mi/${MEM_OPEN_TERMINAL}Mi RAM (request/limit)"
  echo "   👥 Max sessions: ${OPEN_TERMINAL_MAX_SESSIONS}"
  if [ -n "$(open_terminal_blocked_public_ip)" ]; then
    echo "   🛡️  Egress: private networks and this server's public IP ($(open_terminal_blocked_public_ip)) blocked"
  elif [ "${OPEN_TERMINAL_BLOCK_PUBLIC_IP:-true}" = "true" ]; then
    echo "   🛡️  Egress: private networks blocked (public IP not detected, not blocked)"
  else
    echo "   🛡️  Egress: private networks blocked; public IP NOT blocked (block_public_ip: false)"
  fi
  show_open_terminal_warnings
  echo "✅ Open Terminal configuration completed"
}
