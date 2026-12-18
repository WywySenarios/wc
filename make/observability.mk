OBS_NAMESPACE    ?= observability
OBS_BASE_VALUES  ?= k8s/observability/base
OBS_LOCAL_VALUES ?= k8s/overlays/local-dev/observability
OBS_DASHBOARDS   ?= k8s/observability/dashboards

OTEL_COLLECTOR_VERSION ?= 0.184.3
TEMPO_VERSION          ?= 1.24.4
LOKI_VERSION           ?= 7.7.0
PROMETHEUS_VERSION     ?= 31.2.0
GRAFANA_VERSION        ?= 10.5.15

OBS_SOURCES := $(wildcard $(OBS_BASE_VALUES)/*.yaml $(OBS_LOCAL_VALUES)/*.yaml) \
	$(shell find $(OBS_DASHBOARDS) -type f)
OBS_STAMP := $(STAMP_DIR)/k3s-observability.stamp

.PHONY: k3s-observability obs-pf

k3s-observability: $(OBS_STAMP)

$(OBS_STAMP): $(OBS_SOURCES) make/observability.mk | $(STAMP_DIR)
	@command -v helm >/dev/null || { echo "k3s-observability: helm is required" >&2; exit 1; }
	helm repo add grafana https://grafana.github.io/helm-charts --force-update
	helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts --force-update
	helm repo update
	helm upgrade --install loki grafana/loki \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(OBS_NAMESPACE) --create-namespace \
		--version $(LOKI_VERSION) \
		-f $(OBS_BASE_VALUES)/loki-values.yaml \
		-f $(OBS_LOCAL_VALUES)/loki-values.yaml \
		--wait --timeout 5m
	helm upgrade --install tempo grafana/tempo \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(OBS_NAMESPACE) \
		--version $(TEMPO_VERSION) \
		-f $(OBS_BASE_VALUES)/tempo-values.yaml \
		-f $(OBS_LOCAL_VALUES)/tempo-values.yaml \
		--wait --timeout 5m
	helm upgrade --install prometheus prometheus-community/prometheus \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(OBS_NAMESPACE) \
		--version $(PROMETHEUS_VERSION) \
		-f $(OBS_BASE_VALUES)/prometheus-values.yaml \
		-f $(OBS_LOCAL_VALUES)/prometheus-values.yaml \
		--wait --timeout 5m
	helm upgrade --install otel open-telemetry/opentelemetry-collector \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(OBS_NAMESPACE) \
		--version $(OTEL_COLLECTOR_VERSION) \
		-f $(OBS_BASE_VALUES)/collector-values.yaml \
		-f $(OBS_LOCAL_VALUES)/collector-values.yaml \
		--wait --timeout 5m
	helm upgrade --install grafana grafana/grafana \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(OBS_NAMESPACE) \
		--version $(GRAFANA_VERSION) \
		-f $(OBS_BASE_VALUES)/grafana-values.yaml \
		-f $(OBS_LOCAL_VALUES)/grafana-values.yaml \
		--wait --timeout 5m
	$(KUSTOMIZE) build $(OBS_DASHBOARDS) | $(KUBECTL) apply -f -
	touch $@

obs-pf:
	$(KUBECTL) -n $(OBS_NAMESPACE) port-forward svc/grafana 3000:80
