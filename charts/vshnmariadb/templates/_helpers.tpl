{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "mariadb.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "mariadb.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "mariadb.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- /*
Credit: @technosophos
https://github.com/technosophos/common-chart/
labels.standard prints the standard Helm labels.
The standard labels are frequently used in metadata.
*/ -}}
{{- define "labels.standard" -}}
app: {{ template "mariadb.name" . }}
heritage: {{ .Release.Service | quote }}
release: {{ .Release.Name | quote }}
chart: {{ template "chartref" . }}
{{- end -}}


{{- /*
Credit: @technosophos
https://github.com/technosophos/common-chart/
chartref prints a chart name and version.
It does minimal escaping for use in Kubernetes labels.
Example output:
  zookeeper-1.2.3
  wordpress-3.2.1_20170219
*/ -}}
{{- define "chartref" -}}
  {{- replace "+" "_" .Chart.Version | printf "%s-%s" .Chart.Name -}}
{{- end -}}

{{/*
Loads the selected plan from the configured plans file.

- Defaults to plans.yaml.
- Merges global defaults into the selected plan.
- Returns nothing if no plan is selected.
- Returns nothing if the selected plan does not exist.
*/}}
{{- define "mariadb.plans" -}}
{{- $root := .root -}}
{{- $plan := $root.Values.plan -}}
{{- $file := $root.Values.plansFile | default "plans.yaml" -}}
{{- $data := fromYaml ($root.Files.Get $file) | default dict -}}
{{- $plans := index $data "plans" | default dict -}}

{{- if and $plan (hasKey $plans $plan) -}}
  {{- $defaults := index $data "defaults" | default dict -}}
  {{- $selected := index $plans $plan | default dict -}}
  {{- toYaml (mergeOverwrite (deepCopy $defaults) $selected) -}}
{{- end -}}
{{- end -}}


{{/*
Converts a basic INI string into YAML.
*/}}
{{- define "mariadb.iniToDict" -}}
{{- if not . -}}
  {{- "{}" -}}
{{- else -}}
  {{- $yaml := regexReplaceAll "(?m)^\\s*\\[([^\\]]+)\\]\\s*$" . "${1}:" -}}
  {{- $yaml = regexReplaceAll "(?m)^(\\s*)([^=]+?)\\s*=\\s*(.*)$" $yaml "${1}${2}: ${3}" -}}
  {{- $yaml -}}
{{- end -}}
{{- end -}}


{{/*
Merges the selected plan with user values.
- Only root-level fields defined in the plan are rendered.
- Nested maps are recursively merged.
- User values override plan values.
- Explicit false, 0 and empty strings are preserved.

Special handling:
- galera: defaults galera.enabled to false.
  When disabled, only enabled: false is rendered.
- myCnf:
  - Missing user value: use plan configuration.
  - Explicit empty string: clear plan configuration.
  - Non-empty user value: merge INI settings.
*/}}
{{- define "mariadb.planMerge" -}}
{{- $root := .root -}}
{{- $plan := fromYaml (
  include "mariadb.plans" (dict "root" $root)
) | default dict -}}

{{- $mergedVal := dict -}}
{{- range $planField, $planVal := $plan -}}

  {{- $existsInValues := hasKey $root.Values $planField -}}
  {{- $valFromValues := index $root.Values $planField -}}

  {{/* myCnf handling */}}
  {{- if eq $planField "myCnf" -}}
    {{- if and $existsInValues (kindIs "string" $valFromValues) (eq $valFromValues "") -}}
      {{- $_ := set $mergedVal $planField "" -}}
    {{- else -}}
      {{- $planIniDict := fromYaml (
        include "mariadb.iniToDict" $planVal
      ) | default dict -}}
      {{- $valuesIniDict := dict -}}
      {{- if $existsInValues -}}
        {{- $valuesIniDict = fromYaml (
          include "mariadb.iniToDict" $valFromValues
        ) | default dict -}}
      {{- end -}}
      {{- $mergedIniDict := mergeOverwrite
        (deepCopy $planIniDict)
        $valuesIniDict
      -}}
      {{- $ini := "" -}}
      {{- range $section, $settings := $mergedIniDict -}}
        {{- $ini = print $ini "[" $section "]\n" -}}
        {{- range $setting, $value := $settings -}}
          {{- $ini = print $ini "  " $setting "=" $value "\n" -}}
        {{- end -}}
      {{- end -}}
      {{- $_ := set $mergedVal $planField (trimSuffix "\n" $ini) -}}
    {{- end -}}
  {{- else -}}
    {{- if and
      (kindIs "map" $planVal)
      (kindIs "map" $valFromValues)
    -}}
      {{- $merged := mergeOverwrite
        (deepCopy $planVal)
        $valFromValues
      -}}
      {{- $_ := set $mergedVal $planField $merged -}}
    {{- else if $existsInValues -}}
      {{- $_ := set $mergedVal $planField $valFromValues -}}
    {{- else -}}
      {{- $_ := set $mergedVal $planField $planVal -}}
    {{- end -}}
  {{- end -}}
{{- end -}}


{{- if hasKey $plan "galera" -}}
  {{- $galera := index $mergedVal "galera" | default dict -}}
  {{- if not (hasKey $galera "enabled") -}}
    {{- $_ := set $galera "enabled" false -}}
  {{- end -}}
  {{- if eq ($galera.enabled | toString) "false" -}}
    {{- $_ := set $mergedVal "galera" (dict "enabled" false) -}}
  {{- else -}}
    {{- $_ := set $mergedVal "galera" $galera -}}
  {{- end -}}
{{- end -}}

{{- if $mergedVal -}}
  {{- toYaml $mergedVal -}}
{{- end -}}

{{- end -}}
