#!/bin/bash

# ============================================================================
# OPENTERMINAL.SH - Open Terminal Component Configuration
# ============================================================================
# Open Terminal gives the AI (and users) a real shell, a file browser and code
# execution inside OpenWebUI. Lair deploys it in built-in multi-user mode:
# one Linux account and home per OpenWebUI user, inside ONE shared container.
# This separates workspaces but is NOT a security boundary between users.

# Apply platform defaults for resources (only for values not set by config)
set_open_terminal_platform_defaults() {
  if [ "${IS_DGX_SPARK:-n}" = "y" ]; then
    # Unified memory: the terminal takes RAM from the models, keep it bounded
    CPU_OPEN_TERMINAL_REQ=${CPU_OPEN_TERMINAL_REQ_OVERRIDE:-1000}
    CPU_OPEN_TERMINAL=${CPU_OPEN_TERMINAL_OVERRIDE:-8000}
    MEM_OPEN_TERMINAL_REQ=${MEM_OPEN_TERMINAL_REQ_OVERRIDE:-2048}
    MEM_OPEN_TERMINAL=${MEM_OPEN_TERMINAL_OVERRIDE:-16384}
  else
    CPU_OPEN_TERMINAL_REQ=${CPU_OPEN_TERMINAL_REQ_OVERRIDE:-$CPU_OPEN_TERMINAL_REQ}
    CPU_OPEN_TERMINAL=${CPU_OPEN_TERMINAL_OVERRIDE:-$CPU_OPEN_TERMINAL}
    MEM_OPEN_TERMINAL_REQ=${MEM_OPEN_TERMINAL_REQ_OVERRIDE:-$MEM_OPEN_TERMINAL_REQ}
    MEM_OPEN_TERMINAL=${MEM_OPEN_TERMINAL_OVERRIDE:-$MEM_OPEN_TERMINAL}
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

  # Storage for the home directories of all users
  ask_storage_gb "Open Terminal home directories" "50" "OPEN_TERMINAL_STORAGE_SIZE"
  OPEN_TERMINAL_STORAGE_GB=${OPEN_TERMINAL_STORAGE_SIZE%Gi}

  # Memory limit (shared by all users)
  set_open_terminal_platform_defaults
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
  show_open_terminal_warnings
  echo "✅ Open Terminal configuration completed"
}
