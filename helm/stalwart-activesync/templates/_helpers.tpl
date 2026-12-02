{{/* Chart name. */}}
{{- define "eas.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* Fully qualified name, release-prefixed unless it already contains the chart name. */}}
{{- define "eas.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "eas.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "eas.selectorLabels" -}}
app.kubernetes.io/name: {{ include "eas.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "eas.labels" -}}
helm.sh/chart: {{ include "eas.chart" . }}
{{ include "eas.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: stalwart
{{- end }}

{{- define "eas.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "eas.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "eas.image" -}}
{{- if .Values.image.digest }}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion | toString) }}
{{- end }}
{{- end }}

{{/* Public origin: explicit, else https://<first ingress or HTTPRoute host>. */}}
{{- define "eas.publicUrl" -}}
{{- if .Values.publicUrl }}
{{- .Values.publicUrl | trimSuffix "/" }}
{{- else if and .Values.ingress.enabled .Values.ingress.hosts }}
{{- printf "https://%s" (first .Values.ingress.hosts).host }}
{{- else if and .Values.httpRoute.enabled .Values.httpRoute.hostnames }}
{{- printf "https://%s" (first .Values.httpRoute.hostnames) }}
{{- else }}
{{- fail "publicUrl is required (or enable ingress/httpRoute with a host to derive it from)" }}
{{- end }}
{{- end }}

{{- define "eas.dbUrl" -}}
{{- if .Values.databaseUrl }}
{{- .Values.databaseUrl }}
{{- else }}
{{- printf "sqlite://%s/eas.db" (.Values.persistence.mountPath | trimSuffix "/") }}
{{- end }}
{{- end }}

{{- define "eas.adminSecretName" -}}
{{- if .Values.admin.existingSecret }}
{{- .Values.admin.existingSecret }}
{{- else }}
{{- printf "%s-admin" (include "eas.fullname" .) }}
{{- end }}
{{- end }}

{{- define "eas.adminSecretKey" -}}
{{- if .Values.admin.existingSecret }}
{{- .Values.admin.existingSecretKey }}
{{- else }}
{{- "admin-token" }}
{{- end }}
{{- end }}

{{- define "eas.pvcName" -}}
{{- default (printf "%s-data" (include "eas.fullname" .)) .Values.persistence.existingClaim }}
{{- end }}

{{/* Paths routed to the gateway: the EAS endpoint plus autodiscover. */}}
{{- define "eas.autodiscoverPaths" -}}
- /autodiscover/autodiscover.xml
- /Autodiscover/Autodiscover.xml
- /AutoDiscover/AutoDiscover.xml
{{- end }}

{{- define "eas.validate" -}}
{{- if not .Values.stalwart.url }}
{{- fail "stalwart.url is required, e.g. http://stalwart.mail.svc.cluster.local:8080" }}
{{- end }}
{{- if and (gt (int .Values.replicaCount) 1) (hasPrefix "sqlite:" (include "eas.dbUrl" .)) }}
{{- fail "replicaCount > 1 is not supported with the SQLite state database" }}
{{- end }}
{{- $_ := include "eas.publicUrl" . }}
{{- end }}
