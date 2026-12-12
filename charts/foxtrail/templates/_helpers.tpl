{{/*
Names. Every resource is named after the release (or fullnameOverride):
<name> for Foxtrail, <name>-devlake and <name>-collector for the others.
*/}}
{{- define "foxtrail.fullname" -}}
{{- default .Release.Name .Values.fullnameOverride | trunc 50 | trimSuffix "-" -}}
{{- end -}}

{{- define "foxtrail.devlakeName" -}}
{{- printf "%s-devlake" (include "foxtrail.fullname" .) -}}
{{- end -}}

{{- define "foxtrail.collectorName" -}}
{{- printf "%s-collector" (include "foxtrail.fullname" .) -}}
{{- end -}}

{{- define "foxtrail.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: foxtrail
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/* Selector labels; call with (dict "ctx" . "component" "foxtrail"). */}}
{{- define "foxtrail.selectorLabels" -}}
app.kubernetes.io/name: foxtrail
app.kubernetes.io/instance: {{ .ctx.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end -}}

{{- define "foxtrail.image" -}}
{{- printf "%s:%s" .Values.image.repository (default .Chart.AppVersion .Values.image.tag) -}}
{{- end -}}

{{/* publicUrl without a trailing slash. */}}
{{- define "foxtrail.publicUrl" -}}
{{- .Values.publicUrl | trimSuffix "/" -}}
{{- end -}}

{{/* The host name of publicUrl, without a port. */}}
{{- define "foxtrail.publicHost" -}}
{{- regexReplaceAll ":[0-9]+$" (urlParse .Values.publicUrl).host "" -}}
{{- end -}}

{{/* One setting read from a Secret whose key is the variable's own name. */}}
{{- define "foxtrail.secretKeyEnv" -}}
- name: {{ .name }}
  valueFrom:
    secretKeyRef:
      name: {{ .secret }}
      key: {{ .name }}
      {{- if .optional }}
      optional: true
      {{- end }}
{{- end -}}

{{/* One plain setting. */}}
{{- define "foxtrail.valueEnv" -}}
- name: {{ .name }}
  value: {{ .value | toString | quote }}
{{- end -}}

{{/*
Foxtrail's environment: the settings of the README's configuration table,
and nothing else unless the values add them through env and secretEnv.
Secret settings are read from .Values.secrets.name, under keys named as the
variables; only the optional ones are marked optional.
*/}}
{{- define "foxtrail.env" -}}
{{- $s := .Values.secrets.name -}}
{{- $microsoft := eq .Values.auth.mode "microsoft" -}}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_PUBLIC_URL" "value" (include "foxtrail.publicUrl" .)) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_DATABASE_URL" "secret" $s) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_SESSION_SECRET" "secret" $s) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_LICENSE_KEY" "secret" $s) }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_GITHUB_APP_ID" "value" .Values.github.appId) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_GITHUB_APP_PRIVATE_KEY" "secret" $s) }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_INITIAL_ADMIN_EMAIL" "value" .Values.initialAdmin.email) }}
{{- if not $microsoft }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_INITIAL_ADMIN_PASSWORD" "secret" $s "optional" true) }}
{{- end }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_AUTH_MODE" "value" .Values.auth.mode) }}
{{- if $microsoft }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_OIDC_ISSUER" "value" .Values.auth.oidc.issuer) }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_OIDC_CLIENT_ID" "value" .Values.auth.oidc.clientId) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_OIDC_CLIENT_SECRET" "secret" $s) }}
{{- end }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_GITHUB_WEBHOOK_SECRET" "secret" $s "optional" true) }}
{{ include "foxtrail.secretKeyEnv" (dict "name" "FOXTRAIL_MODEL_API_KEY" "secret" $s "optional" true) }}
{{- with .Values.model.baseUrl }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_MODEL_BASE_URL" "value" .) }}
{{- end }}
{{- with .Values.model.id }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_MODEL_ID" "value" .) }}
{{- end }}
{{- with .Values.alternateHost }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_ALTERNATE_HOST" "value" .) }}
{{- end }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_DEVLAKE_URL" "value" (printf "http://%s:8080" (include "foxtrail.devlakeName" .))) }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_ZOEKT_URL" "value" "http://127.0.0.1:6070") }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_DATA_DIR" "value" "/data") }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_PORT" "value" "8000") }}
{{ include "foxtrail.valueEnv" (dict "name" "CTAGS_COMMAND" "value" "/usr/bin/universal-ctags") }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_SCHEDULER_ENABLED" "value" "true") }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_DEVLAKE_SCHEMA" "value" .Values.devlake.schema) }}
{{- with .Values.delivery.collectCron }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_DELIVERY_COLLECT_CRON" "value" .) }}
{{- end }}
{{- with .Values.delivery.syncMinutes }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_DELIVERY_SYNC_MINUTES" "value" .) }}
{{- end }}
{{- with .Values.usageRetentionDays }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_USAGE_RETENTION_DAYS" "value" .) }}
{{- end }}
{{- if ne (toString .Values.productsEnabled) "" }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_PRODUCTS_ENABLED" "value" .Values.productsEnabled) }}
{{- end }}
{{- if ne (toString .Values.aiAttributionEnabled) "" }}
{{ include "foxtrail.valueEnv" (dict "name" "FOXTRAIL_AI_ATTRIBUTION_ENABLED" "value" .Values.aiAttributionEnabled) }}
{{- end }}
{{- range $name, $value := .Values.env }}
{{ include "foxtrail.valueEnv" (dict "name" $name "value" $value) }}
{{- end }}
{{- range .Values.secretEnv }}
{{ include "foxtrail.secretKeyEnv" (dict "name" . "secret" $s) }}
{{- end }}
{{- end -}}

{{/* The Collector file for collector.config. */}}
{{- define "foxtrail.collectorFile" -}}
{{- $files := dict "foxtrail" "foxtrail.yaml" "datadog" "foxtrail-datadog.yaml" "newrelic" "foxtrail-newrelic.yaml" -}}
{{- printf "files/collector/%s" (get $files .Values.collector.config) -}}
{{- end -}}

{{/* Container security context shared by every container. */}}
{{- define "foxtrail.containerSecurity" -}}
allowPrivilegeEscalation: false
capabilities:
  drop:
    - ALL
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{/* Pod labels; call with (dict "ctx" . "component" "foxtrail"). */}}
{{- define "foxtrail.podLabels" -}}
{{ include "foxtrail.selectorLabels" . }}
app.kubernetes.io/version: {{ .ctx.Chart.AppVersion | quote }}
helm.sh/chart: {{ printf "%s-%s" .ctx.Chart.Name .ctx.Chart.Version | replace "+" "_" }}
{{- end -}}

{{/*
Sizes: the requests, limits and /data size each size starts from. SIZES.md
at the top of the repository has the same table. Values the user sets under
resources, devlake.resources and persistence.size win, part by part.
*/}}
{{- define "foxtrail.sizes" -}}
small:
  foxtrail: {requests: {cpu: "1", memory: 4Gi}, limits: {memory: 16Gi}}
  zoekt: {requests: {cpu: 250m, memory: 1Gi}, limits: {memory: 4Gi}}
  devlake: {requests: {cpu: 500m, memory: 1Gi}, limits: {memory: 4Gi}}
  data: 100Gi
medium:
  foxtrail: {requests: {cpu: "3", memory: 12Gi}, limits: {memory: 24Gi}}
  zoekt: {requests: {cpu: "1", memory: 4Gi}, limits: {memory: 8Gi}}
  devlake: {requests: {cpu: "1", memory: 4Gi}, limits: {memory: 8Gi}}
  data: 250Gi
large:
  foxtrail: {requests: {cpu: "6", memory: 24Gi}, limits: {memory: 48Gi}}
  zoekt: {requests: {cpu: "2", memory: 8Gi}, limits: {memory: 16Gi}}
  devlake: {requests: {cpu: "2", memory: 8Gi}, limits: {memory: 16Gi}}
  data: 500Gi
{{- end -}}

{{/* The size's row. */}}
{{- define "foxtrail.sizeRow" -}}
{{- $sizes := include "foxtrail.sizes" . | fromYaml -}}
{{- toYaml (get $sizes (default "small" .Values.size)) -}}
{{- end -}}

{{/* Resources for one part; call with (dict "ctx" . "part" "foxtrail" "override" .Values.resources.foxtrail). */}}
{{- define "foxtrail.resources" -}}
{{- $row := include "foxtrail.sizeRow" .ctx | fromYaml -}}
{{- toYaml (mergeOverwrite (deepCopy (get $row .part)) (deepCopy (default dict .override))) -}}
{{- end -}}

{{/* The /data size. */}}
{{- define "foxtrail.dataSize" -}}
{{- $row := include "foxtrail.sizeRow" . | fromYaml -}}
{{- default (get $row "data") .Values.persistence.size -}}
{{- end -}}

{{/* The ingress preset in effect: className alb means aws-alb. */}}
{{- define "foxtrail.ingressPreset" -}}
{{- $i := .Values.ingress -}}
{{- if $i.preset -}}
{{- $i.preset -}}
{{- else if eq $i.className "alb" -}}
aws-alb
{{- end -}}
{{- end -}}

{{/* The TLS Secret name the Ingress uses, or empty. */}}
{{- define "foxtrail.tlsSecretName" -}}
{{- $i := .Values.ingress -}}
{{- if and (eq (include "foxtrail.ingressPreset" .) "azure-app-routing") $i.azure.keyVaultCertificateUri -}}
{{- printf "keyvault-%s" (include "foxtrail.fullname" .) -}}
{{- else -}}
{{- $i.tlsSecretName -}}
{{- end -}}
{{- end -}}

{{/* gke: whether the chart makes a ManagedCertificate. */}}
{{- define "foxtrail.gkeManagedCertificate" -}}
{{- $i := .Values.ingress -}}
{{- if and $i.enabled (eq (include "foxtrail.ingressPreset" .) "gke") (eq $i.scheme "internet-facing") $i.gke.managedCertificate (not $i.tlsSecretName) -}}
true
{{- end -}}
{{- end -}}
