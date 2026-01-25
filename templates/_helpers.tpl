{{- define "orate-application.name" -}}
{{- default .Chart.Name .Values.name | trunc 63 | trimSuffix "-" -}}
{{- end }}

{{- define "orate-application.labels" -}}
app.kubernetes.io/name: {{ include "orate-application.name" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: orate
{{- end }}

{{- define "orate-application.strategy" -}}
{{- if not .Values.rollout.enabled -}}
none
{{- else -}}
{{- $strategy := .Values.rollout.strategy | default "canary" -}}
{{- if and (ne $strategy "canary") (ne $strategy "blueGreen") -}}
{{- fail (printf "rollout.strategy must be canary or blueGreen, got %q" $strategy) -}}
{{- end -}}
{{- $strategy -}}
{{- end -}}
{{- end }}

{{- define "orate-application.isAgent" -}}
{{- $workload := .Values.workload | default "model" -}}
{{- if and (ne $workload "model") (ne $workload "agent") -}}
{{- fail (printf "workload must be model or agent, got %q" $workload) -}}
{{- end -}}
{{- if eq $workload "agent" -}}true{{- end -}}
{{- end }}

{{- define "orate-application.publicPath" -}}
{{- if .Values.kong.enabled -}}
{{- printf "%s/%s" (.Values.kong.pathPrefix | default "/models") (include "orate-application.name" .) -}}
{{- end -}}
{{- end }}

{{- define "orate-application.istioHost" -}}
{{- $host := .Values.ingress.host | default "" -}}
{{- if or (eq $host "") (eq $host "*") -}}
{{- printf "%s.local" (include "orate-application.name" .) -}}
{{- else -}}
{{- $host -}}
{{- end -}}
{{- end }}

{{- define "orate-application.modelType" -}}
{{- default (include "orate-application.name" .) .Values.predictionLog.modelType -}}
{{- end }}

{{- define "orate-application.loggerService" -}}
{{- default "http://prediction-logger.prediction-logger.svc.cluster.local" .Values.predictionLog.loggerService | trimSuffix "/" -}}
{{- end }}

{{- define "orate-application.kongPlugins" -}}
{{- $name := include "orate-application.name" . -}}
{{- $plugins := list -}}
{{- if not .Values.kserve.enabled -}}
{{- $plugins = append $plugins (printf "%s-mesh-host" $name) -}}
{{- if .Values.predictionLog.enabled -}}
{{- $plugins = append $plugins (printf "%s-predict-buffer" $name) -}}
{{- $plugins = append $plugins (printf "%s-predict-log" $name) -}}
{{- end -}}
{{- end -}}
{{- join "," $plugins -}}
{{- end }}

{{- define "orate-application.kongBackend" -}}
{{- if .Values.kserve.enabled -}}
{{- printf "%s-predictor" (include "orate-application.name" .) -}}
{{- else -}}
{{- printf "%s-mesh-ingress" (include "orate-application.name" .) -}}
{{- end -}}
{{- end }}
