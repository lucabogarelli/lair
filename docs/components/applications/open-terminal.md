# 💻 Open Terminal - Shell & Code Execution for OpenWebUI

> **Guide to the optional Open Terminal component: what it does, how to enable it, security model, configuration and troubleshooting**

[Open Terminal](https://github.com/open-webui/open-terminal) gives the AI in OpenWebUI a real computer to work on: it can run commands and code, read and write files, convert documents and start small web servers. Users also get a **file browser** and a **terminal pane** inside OpenWebUI.

Lair deploys it in **built-in multi-user mode**: every OpenWebUI user gets a personal Linux account and a private home folder, inside **one shared container**.

---

## 🎯 Overview

### ✨ **Key Features**
- **🧑‍💻 Code execution**: the AI runs Python, Node.js, shell commands and more
- **📁 File browser**: browse, upload, download and edit files from OpenWebUI
- **🖥️ Terminal pane**: an interactive shell in the browser
- **👥 Multi-user**: one Linux account and home folder per OpenWebUI user
- **🔑 Automatic API key**: generated once and kept across upgrades
- **🛡️ Network isolation**: reachable only from OpenWebUI, no access to internal services or to the server itself

### 🔗 **Integration Points**
- **OpenWebUI**: the only client; it proxies every request (Admin → Settings → Integrations → Open Terminal)
- **Longhorn / StorageClass**: persistent home folders for all users
- **Velero**: home folders are included in the `lair` namespace backups

### 📦 **Platform defaults**

| Platform | Enabled by default | Notes |
|----------|-------------------|-------|
| **DGX Spark** | ✅ Yes | Validated: 16 GiB RAM limit, 8 CPU, 50 GiB storage |
| **Standard (x86_64, e.g. OVHcloud VPS)** | ❌ No | Enable it in the config file or during interactive setup; resources are sized on the machine |
| **Jetson** | ❌ No (not recommended) | Flannel does not enforce NetworkPolicies; the image is ~4 GB |

---

## ⚠️ Security Model

Multi-user mode **separates workspaces, it is not a security boundary between users**. All users share one kernel, one process list, one network namespace and the same CPU/RAM. Creating the per-user accounts needs elevated privileges inside the container, so a determined user can become root inside it.

Use it only when **all users of the Lair instance are trusted at the same level**. For untrusted users (open signup, public portals) Open Terminal needs one container per user, which is provided by the Open WebUI *Terminals* orchestrator (enterprise license) and is not part of Lair.

What Lair adds on top:

| Protection | How |
|------------|-----|
| No access to the Kubernetes API | `automountServiceAccountToken: false` |
| Only OpenWebUI can reach the terminal | `NetworkPolicy` ingress from `app: openwebui` |
| No access to internal services | `NetworkPolicy` egress blocks `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16` (PostgreSQL, Redis, MinIO, Ollama, LAN, cloud metadata). Internet and cluster DNS stay reachable |
| No access to the server itself | The server's **public IP** (detected by `setup.sh`) is blocked too. See below |
| Not exposed outside the cluster | `ClusterIP` service, no Ingress |
| Inference keeps priority | low `PriorityClass` (`-100`): under memory pressure the terminal is evicted first |
| API key not in environment variables | mounted as a file (`OPEN_TERMINAL_API_KEY_FILE`) |

### 🌐 **Why the server's public IP is blocked**

On a VPS (e.g. OVHcloud) the public IP is assigned to the server itself. A connection from a terminal shell to that IP never leaves the machine: it reaches every service listening on the host, such as SSH (22), the Kubernetes API (16443 on MicroK8s) and the kubelet (10250). The provider's firewall sits at the edge of the network and **does not see this traffic**, so for those services a shell would look like someone logged in on the server.

Even with trusted users, commands in Open Terminal are run by the AI, which can be steered by instructions hidden in documents, web pages or emails it reads (*prompt injection*). Blocking the public IP limits what such a command can reach.

**What the block affects** — only connections started from the terminal:

| Who | To what | With the block |
|-----|---------|----------------|
| Users' browsers, internet visitors | the server's sites (OpenWebUI, n8n, MinIO) | ✅ unchanged |
| OpenWebUI | Open Terminal | ✅ unchanged |
| OpenWebUI, n8n, Ollama | each other | ✅ unchanged |
| A terminal shell | any external site (PyPI, GitHub, …) | ✅ allowed |
| A terminal shell | the server's public IP, **including its own public domains** | ❌ blocked |

The only thing lost is calling the server's own services from the terminal through their public domain (e.g. `curl https://n8n.example.com/webhook/...`). Their internal cluster addresses are already blocked by the private-network rule.

On a LAN install (e.g. DGX Spark in an office) the detected public IP is the router's: blocking it is harmless, and the machine's own LAN address is already covered by the private-network rule.

**How to disable it**, where the terminal must call the server's public domains:

```yaml
# Config file, then run setup.sh again
components:
  open_terminal:
    block_public_ip: false
```

```bash
# Existing installation, no setup needed (policies update without restarting the pod)
microk8s helm3 upgrade lair . -n lair -f values.yaml -f <your-config>.yaml \
  --set openTerminal.networkPolicy.blockPublicIp=false
```

If the public IP was not detected during setup, add it manually with `openTerminal.networkPolicy.publicIps` (IPv4, e.g. `["203.0.113.10/32"]`). Extra public IPs of the server (OVHcloud *Additional IP*) can be listed there as well.

> **⚠️ NetworkPolicies need a CNI that enforces them.** Calico (MicroK8s default on standard and DGX Spark installs) does; **Flannel (Jetson) does not**, so on Jetson the network restrictions above have no effect.

---

## 📏 Default Sizing

On **DGX Spark** the values validated on the hardware are used. On every other platform `setup.sh` sizes Open Terminal on the **detected machine**, so it fits small VPS as well:

| Value | Rule | Fallback (machine not detected) |
|-------|------|-------------------------------|
| RAM limit | 25% of total RAM, between 2 and 8 GB | 4 GB |
| CPU limit | half of the cores, between 1 and 4 | 2 |
| Requests | 100m CPU, 512 MiB RAM (small, so the pod fits nodes with little free CPU; the limit allows bursts) | same |
| Home storage | 10% of the storage available to Lair, between 5 and 50 GB | 10 GB |
| Max sessions | ~8 per GB of RAM limit, between 16 and 64 | 16 |
| Temporary disk (ephemeral) | 512 MiB request, 5 GiB limit (DGX Spark: 1/20 GiB) | same |

Resulting defaults on the current OVHcloud VPS range:

| VPS | Machine | RAM limit | CPU limit | Storage | Sessions |
|-----|---------|-----------|-----------|---------|----------|
| VPS-1 | 2 vCores, 4 GB, 40 GB | ⚠️ not recommended (less than 8 GB RAM; the image alone is ~4 GB of disk) | | | |
| VPS-2 | 4 vCores, 8 GB, 75 GB | 2 GB | 2 | ~6 GB | 16 |
| VPS-3 | 6 vCores, 12 GB, 100 GB | 3 GB | 3 | ~8 GB | 24 |
| VPS-4 | 8 vCores, 24 GB, 200 GB | 6 GB | 4 | ~16 GB | 48 |
| DGX Spark | 20 cores, 128 GB unified | 16 GB | 8 | 50 GB | 64 |

*Storage depends on the free disk at install time (Lair uses 80% of it). A volume is never shrunk: if a later run of `setup.sh` computes a smaller size, the existing volume keeps its current size.*

Any value set in the config file wins over the computed one.

---

## 🚀 Enabling Open Terminal

### **With a config file**
```yaml
storage:
  open_terminal: ""          # GB, home folders of ALL users ("" = sized on the machine)

components:
  open_terminal:
    enabled: true
    memory_limit_gb: ""      # shared by all users ("" = sized on the machine)
    cpu_limit: ""            # cores ("" = sized on the machine)
    max_sessions: ""         # concurrent sessions, all users ("" = sized on the machine)
    block_public_ip: true    # block this server's public IP for terminal shells
```

```bash
cd helm-chart
sudo ./setup.sh --config lair-config-template-dgx-spark.yaml
```

### **Interactive setup**
`./setup.sh` asks whether to enable Open Terminal (default: **yes** on DGX Spark, **no** elsewhere), then proposes the storage size and the memory limit computed for the machine.

### **Directly with Helm**
```bash
microk8s helm3 upgrade lair . -n lair -f values.yaml -f <your-config>.yaml \
  --set openTerminal.enabled=true
```

---

## 🏗️ How It Works

```
 Browser ──► OpenWebUI ──(proxy, Bearer API key)──► lair-open-terminal:8000
                                                       │
                                     ┌─────────────────┴──────────────────┐
                                     │ Deployment open-terminal (1 pod)   │
                                     │  /home/<user-id>  one per user     │
                                     │  PVC open-terminal-homes (RWO)     │
                                     └────────────────────────────────────┘
```

| Resource | Name | Purpose |
|----------|------|---------|
| Deployment | `open-terminal` | 1 replica, `Recreate` strategy (multi-user state lives in the pod) |
| Service | `lair-open-terminal` | `ClusterIP`, port 8000 |
| Secret | `open-terminal-key` | API key (key `api-key`), generated once, `helm.sh/resource-policy: keep` |
| PVC | `open-terminal-homes` | `/home` of all users, `helm.sh/resource-policy: keep` |
| NetworkPolicy | `open-terminal-ingress`, `open-terminal-egress` | see Security Model |
| PriorityClass | `lair-open-terminal-low` | evicted before other Lair workloads |

An init container copies the image's `/home` to the volume on first start (a volume mounted on `/home` would otherwise hide it).

**Internal access**: `http://lair-open-terminal.lair.svc.cluster.local:8000` (also in ConfigMap `services-config` as `OPEN_TERMINAL_URL`).

---

## 🔌 Connecting OpenWebUI

On a **new installation** the chart pre-configures the connection (`TERMINAL_SERVER_CONNECTIONS`) with the generated API key, available to all users.

OpenWebUI stores this setting in its database and reads the variable **only on its first start**. On an **existing installation** add the connection manually:

1. **Settings → Admin → Integrations → Open Terminal → +** (not the *Personal* integrations, not *Tool Servers*)
2. **URL**: `http://lair-open-terminal.lair.svc.cluster.local:8000`
3. **API Key**:
   ```bash
   kubectl -n lair get secret open-terminal-key -o jsonpath='{.data.api-key}' | base64 -d; echo
   ```
4. **Auth Type**: `Bearer`, then **Save** and restrict access to groups if needed
5. In a chat, select the terminal with the ☁ icon. The model must use **Native** function calling (default)

---

## ⚙️ Configuration Reference

Helm values (`openTerminal.*` in `values.yaml`):

| Key | Default | Description |
|-----|---------|-------------|
| `enabled` | `false` | Deploy Open Terminal |
| `image.tag` | `0.19.1` | Pinned release. Multi-user mode needs the full image (not `slim`, `alpine` or `openshift`) |
| `maxSessions` | `16` | Concurrent sessions, shared by all users |
| `userPrefix` | `""` | Prefix for the Linux accounts |
| `corsAllowedOrigins` | `""` | Empty = derived from the OpenWebUI ingress hosts, then `openWebUI.baseUrl` |
| `apiKey` / `existingSecret` | `""` | Own key or own Secret (key `api-key`); empty = generated |
| `connection.enabled` | `true` | Pre-configure the OpenWebUI connection (first start only) |
| `connection.accessGrants` | all users, `read` | Who can use the terminal |
| `persistence.size` | `10Gi` | Home folders of all users |
| `persistence.storageClass` | `""` | Empty = the Lair StorageClass |
| `persistence.existingClaim` | `""` | Use an existing PVC (see Migration) |
| `priorityClass.value` | `-100` | Keep it negative: other Lair pods have priority 0 |
| `networkPolicy.enabled` | `true` | Ingress only from OpenWebUI |
| `networkPolicy.blockPrivateEgress` | `true` | Block private networks; `privateCidrs` lists them |
| `networkPolicy.blockPublicIp` | `true` | Also block the server's public IP(s) in `publicIps` (needs `blockPrivateEgress`) |
| `networkPolicy.publicIps` | `[]` | IPv4 addresses to block; `setup.sh` adds the detected public IP |
| `resources` | 100m/512Mi request, 2 CPU/4Gi limit, ephemeral 512Mi/5Gi | Shared by all users; fits a mid-size VPS. `setup.sh` sizes them on the machine |
| `extraEnv` | `[]` | Extra `OPEN_TERMINAL_*` variables (e.g. `OPEN_TERMINAL_PACKAGES`) |

> **💡 DGX Spark**: memory is unified, so RAM used by the terminal is taken from the models. Keep `memory_limit_gb` explicit and leave room for the model you serve.

---

## ✅ Verification

```bash
# Pod running and ready
kubectl -n lair get pods -l app=open-terminal

# The key comes from the Secret (no "API Key:" line = good)
kubectl -n lair logs deploy/open-terminal -c open-terminal | grep -q "API Key" \
  && echo "WARNING: auto-generated key" || echo "OK: key from Secret"

# Health and authenticated call from OpenWebUI
KEY=$(kubectl -n lair get secret open-terminal-key -o jsonpath='{.data.api-key}' | base64 -d)
kubectl -n lair exec deploy/openwebui -- curl -s http://lair-open-terminal.lair.svc.cluster.local:8000/health
kubectl -n lair exec deploy/openwebui -- curl -s -o /dev/null -w "%{http_code}\n" \
  -H "Authorization: Bearer $KEY" http://lair-open-terminal.lair.svc.cluster.local:8000/files/cwd   # 200
```

Then, with two different users, ask the AI to run `whoami && pwd`: each user must see a different account and home.

---

## 🔄 Migrating a Manual Installation

If Open Terminal was installed by hand with resources that have the same names as the chart's, Helm refuses to manage them. To keep the users' home folders and the API key:

1. **Back up** the PVC (Longhorn snapshot/backup or Velero) and the Secret:
   ```bash
   kubectl -n lair get secret open-terminal-key -o yaml > open-terminal-key.backup.yaml
   ```
2. **Hand the existing resources over to Helm**:
   ```bash
   for r in deployment/open-terminal secret/open-terminal-key \
            networkpolicy/open-terminal-ingress networkpolicy/open-terminal-egress; do
     kubectl -n lair get "$r" >/dev/null 2>&1 || continue   # skip what does not exist
     kubectl -n lair label "$r" app.kubernetes.io/managed-by=Helm --overwrite
     kubectl -n lair annotate "$r" meta.helm.sh/release-name=lair meta.helm.sh/release-namespace=lair --overwrite
   done
   ```
3. **Upgrade, reusing the existing volume** (a PVC's StorageClass cannot change):
   ```bash
   microk8s helm3 upgrade lair . -n lair -f values.yaml -f <your-config>.yaml \
     --set openTerminal.enabled=true \
     --set openTerminal.persistence.existingClaim=open-terminal-homes
   ```
4. **Check the egress policy**: the chart's `open-terminal-egress` replaces the manual one and blocks the private networks plus the detected public IP. If the public IP was not detected, set it with `--set openTerminal.networkPolicy.publicIps={<ip>/32}`.
5. **Remove the leftovers** of the manual install that have different names (old Service, PriorityClass, custom StorageClass only if no PVC uses it).
6. **Update the URL** of the existing connection in OpenWebUI to `http://lair-open-terminal.lair.svc.cluster.local:8000`.

> **⚠️** Always upgrade with Helm: `kubectl apply` on resources owned by the chart causes drift.

---

## 🔧 Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| `exceeded its progress deadline` on first install | The full image is ~4 GB | Wait, or pre-pull it on the node. `progressDeadlineSeconds` is already 1800 |
| Pod `Pending`, `PodScheduled: False` | PVC missing or not bound | `kubectl -n lair get pvc open-terminal-homes` and check the StorageClass |
| Terminal works, then **401** after a restart | Empty API key: Open Terminal generates a random one at every start | Put a value in Secret `open-terminal-key` (key `api-key`) and restart; the chart regenerates an empty key automatically |
| Connection timeout from OpenWebUI | NetworkPolicy, or the OpenWebUI pods do not have label `app: openwebui` | `kubectl -n lair get pods --show-labels` |
| Terminal listed but the AI does not use it | Connection disabled, page not refreshed, or model on *Legacy* function calling | Check the toggle, refresh, set function calling to *Native* |
| `pip install` / `curl` to a LAN host fails | Egress to private networks is blocked by design | Set `networkPolicy.blockPrivateEgress: false` only if every user is trusted |
| `curl` to the server's own domain (OpenWebUI, n8n webhook) times out from the terminal | The server's public IP is blocked by design | Set `block_public_ip: false` (see *Why the server's public IP is blocked*) |
| Pod `Pending` with `Insufficient cpu` | Little CPU left to reserve on the node | Lower `resources.requests.cpu` (default 100m) |

---

## 📚 References
- [Open Terminal (GitHub)](https://github.com/open-webui/open-terminal)
- [Open Terminal documentation](https://docs.openwebui.com/features/open-terminal/)
- [Multi-user setup](https://docs.openwebui.com/features/open-terminal/advanced/multi-user)
- [Configuration reference](https://docs.openwebui.com/features/open-terminal/advanced/configuration)
