{{- /*
Kyverno PolicyExceptions for Kasten workloads.
Aggregated into the kyverno-policies chart's additionalPolicyExceptions value.
*/ -}}
{{- define "bigbang.kyvernoPolicyExceptions.kasten" -}}
{{- if eq (include "packageEnabled" (dict "root" . "name" "kasten")) "true" }}
# The upgrade-init init container adds CHOWN and FOWNER to fix ownership of
# existing data on the Kasten PVCs during upgrades.
kasten-upgrade-init:
  spec:
    policyRefs:
      - name: restrict-capabilities
        kind: ValidatingPolicy
    matchConditions:
      - name: kasten-upgrade-init
        expression: >-
          (object.metadata.namespace == 'kasten-io' && ['catalog-svc', 'jobs-svc', 'logging-svc', 'metering-svc'].exists(p, object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith(p)))
# The worker pods that export and restore backup data add CHOWN, FOWNER, and DAC_OVERRIDE
# to read and write volume data owned by any user.
kasten-worker-pods:
  spec:
    policyRefs:
      - name: restrict-capabilities
        kind: ValidatingPolicy
    matchConditions:
      - name: kasten-worker-pods
        expression: >-
          (object.metadata.namespace == 'kasten-io' && object.metadata.?labels.?createdBy.orValue('') in ['kanister', 'Kasten-K10'])
# Kasten services and worker pods need their API tokens to interact with the cluster.
kasten-auto-mount:
  spec:
    policyRefs:
      - name: disallow-auto-mount-service-account-token
        kind: ValidatingPolicy
    matchConditions:
      - name: kasten
        expression: >-
          (object.metadata.namespace == 'kasten-io')
{{- end }}
{{- end -}}
