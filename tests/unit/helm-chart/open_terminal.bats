#!/usr/bin/env bats

# Tests for the optional Open Terminal component (multi-user shell for OpenWebUI)

load "../../helpers/test_helper.bash"

setup() {
  ROOT="$(project_root)"
  # globals.sh is a pure variable-assignment file: safe to source for constants
  source "$ROOT/helm-chart/lib/globals.sh"
  source "$ROOT/helm-chart/lib/components/openterminal.sh"
  IS_DGX_SPARK="n"
  IS_JETSON="n"
  TOTAL_MEMORY_MB=0 TOTAL_CPU=0 CLUSTER_AVAILABLE_STORAGE_GB=0
  OPEN_TERMINAL_STORAGE_GB="" OPEN_TERMINAL_MAX_SESSIONS=""
  OPEN_TERMINAL_BLOCK_PUBLIC_IP="true" PUBLIC_IP=""
  unset CPU_OPEN_TERMINAL_OVERRIDE MEM_OPEN_TERMINAL_OVERRIDE
}

# Generate the openTerminal values block into a temporary file
generate_ot_values() {
  eval "$(load_function_from_file "$ROOT/helm-chart/lib/yaml-generation.sh" generate_open_terminal_yaml_configuration)"
  CONFIG_FILE="$BATS_TEST_TMPDIR/values-test.yaml"
  : > "$CONFIG_FILE"
  ENABLE_OPEN_TERMINAL="y"
  generate_open_terminal_yaml_configuration
}

# Simulate a detected machine: total RAM in GB, cores, storage available to Lair in GB
machine() {
  TOTAL_MEMORY_MB=$(($1 * 1024)) TOTAL_CPU=$2 CLUSTER_AVAILABLE_STORAGE_GB=$3
}

@test "open terminal: disabled by default in the chart values" {
  run grep -A6 '^openTerminal:' "$ROOT/helm-chart/values.yaml"
  [[ "$output" == *"enabled: false"* ]]
}

@test "open terminal: chart defaults fit a mid-size VPS (4Gi limit, 10Gi storage)" {
  run grep -A80 '^openTerminal:' "$ROOT/helm-chart/values.yaml"
  [[ "$output" == *"size: 10Gi"* ]]
  [[ "$output" == *"memory: 4Gi"* ]]
  [[ "$output" == *"ephemeral-storage: 5Gi"* ]]
  [[ "$output" == *"maxSessions: 16"* ]]
}

@test "open terminal: non-interactive disabled resets storage and flag" {
  ENABLE_OPEN_TERMINAL="n"
  OPEN_TERMINAL_STORAGE_GB=50
  configure_openterminal_non_interactive >/dev/null
  [ "$OPEN_TERMINAL_ENABLED" = false ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 0 ]
}

@test "open terminal: OVH VPS-2 (4 vCores, 8 GB, 75 GB) gets small defaults" {
  machine 8 4 60
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$OPEN_TERMINAL_ENABLED" = true ]
  [ "$MEM_OPEN_TERMINAL" -eq 2048 ]
  [ "$CPU_OPEN_TERMINAL" -eq 2000 ]
  [ "$MEM_OPEN_TERMINAL_REQ" -eq 512 ]
  [ "$CPU_OPEN_TERMINAL_REQ" -eq 100 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 6 ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 16 ]
  [ "$OPEN_TERMINAL_EPHEMERAL_LIMIT" = "5Gi" ]
}

@test "open terminal: OVH VPS-3 (6 vCores, 12 GB, 100 GB) gets 3 GB / 3 CPU" {
  machine 12 6 80
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 3072 ]
  [ "$CPU_OPEN_TERMINAL" -eq 3000 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 8 ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 24 ]
}

@test "open terminal: OVH VPS-4 (8 vCores, 24 GB, 200 GB) gets 6 GB / 4 CPU" {
  machine 24 8 160
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 6144 ]
  [ "$CPU_OPEN_TERMINAL" -eq 4000 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 16 ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 48 ]
}

@test "open terminal: large machines are capped (8 GB RAM, 4 CPU, 50 GB storage)" {
  machine 128 32 2000
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 8192 ]
  [ "$CPU_OPEN_TERMINAL" -eq 4000 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 50 ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 64 ]
}

@test "open terminal: explicit storage and sessions from the config file are kept" {
  machine 12 6 80
  ENABLE_OPEN_TERMINAL="y"
  OPEN_TERMINAL_STORAGE_GB=20
  OPEN_TERMINAL_MAX_SESSIONS=10
  configure_openterminal_non_interactive >/dev/null
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 20 ]
  [ "$OPEN_TERMINAL_STORAGE_SIZE" = "20Gi" ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 10 ]
}

@test "open terminal: undetected machine falls back to safe values" {
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 4096 ]
  [ "$CPU_OPEN_TERMINAL" -eq 2000 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 10 ]
}

@test "open terminal: warns on machines with less than 8 GB (OVH VPS-1)" {
  machine 4 2 30
  ENABLE_OPEN_TERMINAL="y"
  run configure_openterminal_non_interactive
  [[ "$output" == *"Less than 8 GB of RAM"* ]]
}

@test "open terminal: DGX Spark gets the validated defaults (16 GiB / 8 CPU)" {
  IS_DGX_SPARK="y"
  ENABLE_OPEN_TERMINAL="y"
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 16384 ]
  [ "$CPU_OPEN_TERMINAL" -eq 8000 ]
  [ "$MEM_OPEN_TERMINAL_REQ" -eq 2048 ]
  [ "$OPEN_TERMINAL_STORAGE_GB" -eq 50 ]
  [ "$OPEN_TERMINAL_MAX_SESSIONS" -eq 64 ]
  [ "$OPEN_TERMINAL_EPHEMERAL_LIMIT" = "20Gi" ]
}

@test "open terminal: config file overrides win over platform defaults" {
  IS_DGX_SPARK="y"
  ENABLE_OPEN_TERMINAL="y"
  MEM_OPEN_TERMINAL_OVERRIDE=4096
  CPU_OPEN_TERMINAL_OVERRIDE=2000
  configure_openterminal_non_interactive >/dev/null
  [ "$MEM_OPEN_TERMINAL" -eq 4096 ]
  [ "$CPU_OPEN_TERMINAL" -eq 2000 ]
}

@test "open terminal: generated values contain the enabled block with resources" {
  eval "$(load_function_from_file "$ROOT/helm-chart/lib/yaml-generation.sh" generate_open_terminal_yaml_configuration)"
  CONFIG_FILE="$BATS_TEST_TMPDIR/values-test.yaml"
  : > "$CONFIG_FILE"
  ENABLE_OPEN_TERMINAL="y"
  OPEN_TERMINAL_STORAGE_SIZE="50Gi"
  OPEN_TERMINAL_MAX_SESSIONS=32
  MEM_OPEN_TERMINAL=16384
  OPEN_TERMINAL_EPHEMERAL_LIMIT="20Gi"
  generate_open_terminal_yaml_configuration
  run cat "$CONFIG_FILE"
  [[ "$output" == *"openTerminal:"* ]]
  [[ "$output" == *"enabled: true"* ]]
  [[ "$output" == *"size: 50Gi"* ]]
  [[ "$output" == *"maxSessions: 32"* ]]
  [[ "$output" == *"memory: 16384Mi"* ]]
  [[ "$output" == *"ephemeral-storage: 20Gi"* ]]
}

@test "open terminal: generated values disable the component explicitly" {
  eval "$(load_function_from_file "$ROOT/helm-chart/lib/yaml-generation.sh" generate_open_terminal_yaml_configuration)"
  CONFIG_FILE="$BATS_TEST_TMPDIR/values-test.yaml"
  : > "$CONFIG_FILE"
  ENABLE_OPEN_TERMINAL="n"
  generate_open_terminal_yaml_configuration
  run cat "$CONFIG_FILE"
  [[ "$output" == *"enabled: false"* ]]
  [[ "$output" != *"persistence"* ]]
}

@test "open terminal: totals include it only when enabled" {
  eval "$(load_function_from_file "$ROOT/helm-chart/lib/helpers.sh" calculate_total_allocated_resources)"
  CPU_OPENWEBUI=0 CPU_OLLAMA=0 CPU_N8N=0 CPU_N8N_WORKER=0 CPU_POSTGRES=0 CPU_REDIS=0
  MEM_OPENWEBUI=0 MEM_OLLAMA=0 MEM_N8N=0 MEM_N8N_WORKER=0 MEM_POSTGRES=0 MEM_REDIS=0
  CPU_OPENWEBUI_REQ=0 CPU_OLLAMA_REQ=0 CPU_N8N_REQ=0 CPU_N8N_WORKER_REQ=0 CPU_POSTGRES_REQ=0 CPU_REDIS_REQ=0
  MEM_OPENWEBUI_REQ=0 MEM_OLLAMA_REQ=0 MEM_N8N_REQ=0 MEM_N8N_WORKER_REQ=0 MEM_POSTGRES_REQ=0 MEM_REDIS_REQ=0
  OPENWEBUI_STORAGE_GB=0 OLLAMA_STORAGE_GB=0 N8N_STORAGE_GB=0 PG_STORAGE_GB=0 REDIS_STORAGE_GB=0
  N8N_WORKER_REPLICAS=1 MINIO_ENABLED=false COMFYUI_ENABLED=false

  OPEN_TERMINAL_ENABLED=false ENABLE_OPEN_TERMINAL="n"
  calculate_total_allocated_resources
  local mem_without=$TOTAL_ALLOCATED_MEMORY

  OPEN_TERMINAL_ENABLED=true ENABLE_OPEN_TERMINAL="y"
  MEM_OPEN_TERMINAL=16384 OPEN_TERMINAL_STORAGE_GB=50
  calculate_total_allocated_resources
  [ "$TOTAL_ALLOCATED_MEMORY" -eq $((mem_without + 16384)) ]
  [ "$TOTAL_ALLOCATED_STORAGE" -eq 50 ]
}

@test "open terminal: enabled only in the DGX Spark config template" {
  run grep -A1 '^  open_terminal:' "$ROOT/helm-chart/lair-config-template-dgx-spark.yaml"
  [[ "$output" == *"enabled: true"* ]]
  for tpl in lair-config-template.yaml lair-config-standard.yaml lair-config-template-jetson.yaml; do
    run grep -A5 '^  open_terminal:' "$ROOT/helm-chart/$tpl"
    [[ "$output" == *"enabled: false"* ]]
  done
}

@test "open terminal: the detected public IP is blocked by default" {
  PUBLIC_IP="203.0.113.10"
  generate_ot_values
  run cat "$CONFIG_FILE"
  [[ "$output" == *"blockPublicIp: true"* ]]
  [[ "$output" == *'- "203.0.113.10/32"'* ]]
}

@test "open terminal: block_public_ip false keeps the public IP reachable" {
  PUBLIC_IP="203.0.113.10"
  OPEN_TERMINAL_BLOCK_PUBLIC_IP="false"
  generate_ot_values
  run cat "$CONFIG_FILE"
  [[ "$output" == *"blockPublicIp: false"* ]]
  [[ "$output" != *"203.0.113.10"* ]]
}

@test "open terminal: an undetected public IP adds no rule" {
  PUBLIC_IP="Unable to detect"
  generate_ot_values
  run cat "$CONFIG_FILE"
  [[ "$output" == *"blockPublicIp: true"* ]]
  [[ "$output" != *"publicIps"* ]]
}

@test "open terminal: chart blocks the public IP by default" {
  run grep -A60 '^  networkPolicy:' "$ROOT/helm-chart/values.yaml"
  [[ "$output" == *"blockPublicIp: true"* ]]
}
