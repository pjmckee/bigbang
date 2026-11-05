{{- /*
Kyverno PolicyExceptions for Monitoring (kube-prometheus-stack) workloads.
Aggregated into the kyverno-policies chart's additionalPolicyExceptions value.
*/ -}}
{{- define "bigbang.kyvernoPolicyExceptions.monitoring" -}}
{{- if eq (include "packageEnabled" (dict "root" . "name" "monitoring")) "true" }}
# Prometheus node-exporter mounts host /, /proc and /sys to gather node metrics.
monitoring-node-exporter:
  spec:
    policyRefs:
      - name: restrict-host-path-mount
        kind: ValidatingPolicy
      - name: restrict-volume-types
        kind: ValidatingPolicy
    matchConditions:
      - name: monitoring-node-exporter
        expression: >-
          (object.metadata.namespace == 'monitoring' && object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith('monitoring-monitoring-prometheus-node-exporter'))
{{- end }}
{{- end -}}
