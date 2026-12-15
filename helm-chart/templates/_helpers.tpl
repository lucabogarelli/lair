{{/*
Return a canonical fullname for resources
*/}}
{{- define "lair.fullname" -}}
{{- printf "%s-lair" .Release.Name -}}
{{- end -}}

{{/*
Create a host whitelist string for n8n
*/}}
{{- define "n8n.hostWhitelist" -}}
{{- $whitelist := list "localhost:5678" (printf "n8n.%s.svc.cluster.local" .Values.namespace) "127.0.0.1:5678" -}}
{{- range .Values.ingress.hosts -}}
  {{- if eq .serviceName "n8n" -}}
    {{- $whitelist = append $whitelist .host -}}
  {{- end -}}
{{- end -}}
{{- join "," $whitelist -}}
{{- end -}}

{{/* Velero credentials secret name */}}
{{- define "lair.veleroCredentialsSecretName" -}}
{{- if .Values.velero.credentials.existingSecret -}}
{{- .Values.velero.credentials.existingSecret -}}
{{- else -}}
velero-credentials
{{- end -}}
{{- end -}}

{{/*
Determine the correct StorageClass name based on platform and creation settings
*/}}
{{- define "lair.storageClassName" -}}
{{- if .Values.createStorageClass -}}
  {{- if eq .Values.global.platform "jetson" -}}
    {{- .Values.global.storageClass -}}
  {{- else -}}
    {{- printf "%s-longhorn" .Values.global.storageClass -}}
  {{- end -}}
{{- else -}}
  {{- .Values.global.storageClass -}}
{{- end -}}
{{- end -}}
{{/*
Open Terminal: name of the Secret that holds the API key
*/}}
{{- define "lair.openTerminal.secretName" -}}
{{- .Values.openTerminal.existingSecret | default "open-terminal-key" -}}
{{- end -}}

{{/*
Open Terminal: in-cluster Service name and URL
*/}}
{{- define "lair.openTerminal.serviceName" -}}
{{- printf "%s-open-terminal" .Values.namespace -}}
{{- end -}}

{{- define "lair.openTerminal.url" -}}
{{- printf "http://%s.%s.svc.cluster.local:%v" (include "lair.openTerminal.serviceName" .) .Values.namespace (.Values.openTerminal.port | default 8000) -}}
{{- end -}}

{{/*
Open Terminal: allowed CORS origins.
Explicit value wins; otherwise derived from the OpenWebUI ingress hosts
(LAN: https only if LAN TLS is enabled; public: always https), then from
openWebUI.baseUrl. Empty result means Open Terminal keeps its own default.
*/}}
{{- define "lair.openTerminal.corsOrigins" -}}
{{- if .Values.openTerminal.corsAllowedOrigins -}}
{{- .Values.openTerminal.corsAllowedOrigins -}}
{{- else -}}
{{- $origins := list -}}
{{- if .Values.ingress.lan.enabled -}}
{{- $scheme := ternary "https" "http" (.Values.ingress.lan.enableTLS | default false) -}}
{{- range .Values.ingress.lan.hosts -}}
{{- if and .host (contains "openwebui" .serviceName) -}}
{{- $origins = append $origins (printf "%s://%s" $scheme .host) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if .Values.ingress.public.enabled -}}
{{- range .Values.ingress.public.hosts -}}
{{- if and .host (contains "openwebui" .serviceName) -}}
{{- $origins = append $origins (printf "https://%s" .host) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if and (not $origins) .Values.openWebUI.baseUrl -}}
{{- $origins = append $origins (trimSuffix "/" .Values.openWebUI.baseUrl) -}}
{{- end -}}
{{- $origins | uniq | join "," -}}
{{- end -}}
{{- end -}}
