{{- /* Helm release name for Kasten; defaults to "k10" to match Kasten's dashboard path and documentation. */ -}}
{{- define "bigbang.kasten.releaseName" -}}
{{- default "k10" .Values.packages.kasten.releaseName -}}
{{- end -}}
