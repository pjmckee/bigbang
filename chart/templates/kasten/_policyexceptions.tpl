{{- /*
Kyverno PolicyExceptions for Kasten workloads.
Aggregated into the kyverno-policies chart's additionalPolicyExceptions value.
*/ -}}
{{- define "bigbang.kyvernoPolicyExceptions.kasten" -}}
{{- if eq (include "packageEnabled" (dict "root" . "name" "kasten")) "true" }}
# The upgrade-init init container in the catalog, jobs, logging, and metering pods
# adds CHOWN and FOWNER to fix ownership of existing data on the Kasten PVCs
# during upgrades. The pods still run as non-root (uid 1000).
kasten-upgrade-init:
  spec:
    policyRefs:
      - name: restrict-capabilities
        kind: ValidatingPolicy
    matchConditions:
      - name: kasten-upgrade-init
        expression: >-
          (object.metadata.namespace == 'kasten-io' && ['catalog-svc', 'jobs-svc', 'logging-svc', 'metering-svc'].exists(p, object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith(p)))
{{- end }}
{{- end -}}
