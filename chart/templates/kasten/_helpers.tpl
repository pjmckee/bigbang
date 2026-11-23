{{- /* Helm release name for Kasten. Kasten serves its dashboard under /<release name>/ and its documentation assumes "k10". */ -}}
{{- define "bigbang.kasten.releaseName" -}}
{{- default "k10" .Values.packages.kasten.releaseName -}}
{{- end -}}

{{- /* The SSO certificate authority certificate. */ -}}
{{- define "bigbang.kasten.ssoCACert" -}}
{{- default (dig "certificateAuthority" "cert" "" .Values.sso) .Values.sso.certificate_authority -}}
{{- end -}}

{{- /* Returns "true" when Kasten SSO is enabled and an SSO certificate authority is provided. */ -}}
{{- define "bigbang.kasten.ssoCAEnabled" -}}
{{- and .Values.packages.kasten.enabled .Values.packages.kasten.sso.enabled (not (empty (include "bigbang.kasten.ssoCACert" .))) -}}
{{- end -}}

{{- /* Name of the SSO certificate authority ConfigMap. */ -}}
{{- define "bigbang.kasten.ssoCAName" -}}
{{- default (dig "certificateAuthority" "secretName" "tls-ca-sso" .Values.sso) .Values.sso.secretName -}}
{{- end -}}
