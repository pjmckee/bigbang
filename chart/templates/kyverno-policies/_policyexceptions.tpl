{{- /*
Kyverno PolicyExceptions for the Flux controllers, which aren't a Big Bang package.
Aggregated into the kyverno-policies chart's additionalPolicyExceptions value.
*/ -}}
{{- define "bigbang.kyvernoPolicyExceptions.kyvernoPolicies" -}}
# The Flux controllers legitimately mount their API token (base/flux/kustomization.yaml).
flux-controllers:
  spec:
    policyRefs:
      - name: disallow-auto-mount-service-account-token
        kind: ValidatingPolicy
    matchConditions:
      - name: flux-controllers
        expression: >-
          (object.metadata.namespace == 'flux-system' && (
            object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith('notification-controller') ||
            object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith('helm-controller') ||
            object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith('source-controller') ||
            object.metadata.?name.orValue(object.metadata.?generateName.orValue('')).startsWith('kustomize-controller')
          ))
{{- end -}}
