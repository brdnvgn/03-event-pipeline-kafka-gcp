# Load local secrets (gitignored). Does not touch ~/.zshrc.
ifneq (,$(wildcard .env))
include .env
export
endif

# Resolve relative key path against the repo root (terraform runs from terraform/).
ifneq (,$(GOOGLE_APPLICATION_CREDENTIALS))
export GOOGLE_APPLICATION_CREDENTIALS := $(abspath $(GOOGLE_APPLICATION_CREDENTIALS))
endif

TF_DIR := terraform
TFSTATE_BUCKET ?= $(GCP_PROJECT_ID)-tfstate

KAFKA_NS ?= kafka
KAFKA_RELEASE ?= kafka
KAFKA_CHART ?= oci://registry-1.docker.io/bitnamicharts/kafka
KAFKA_CHART_VERSION ?= 32.4.3
KAFKA_VALUES ?= k8s/kafka/values.yaml
CLUSTER_NAME ?= kafka-lab
CLUSTER_ZONE ?= europe-west1-b
APPS_NS ?= apps
AR_REGION ?= europe-west1
AR_REPO ?= kafka-lab
IMAGE_TAG ?= latest
PRODUCER_IMAGE ?= $(AR_REGION)-docker.pkg.dev/$(GCP_PROJECT_ID)/$(AR_REPO)/producer:$(IMAGE_TAG)
CONSUMER_IMAGE ?= $(AR_REGION)-docker.pkg.dev/$(GCP_PROJECT_ID)/$(AR_REPO)/consumer:$(IMAGE_TAG)

MONITORING_NS ?= monitoring

.PHONY: help setup-gcp unset-gcp tf-bootstrap tf-init tf-plan tf-apply tf-destroy \
	kube-creds kafka-install kafka-topic kafka-status kafka-uninstall \
	ar-bootstrap apps-build apps-push apps-deploy apps-status apps-logs apps-undeploy \
	monitoring-install monitoring-status monitoring-ui monitoring-query monitoring-uninstall

help:
	@echo "Targets:"
	@echo "  setup-gcp             Activate the local SA key and set the GCP project"
	@echo "  unset-gcp             Switch back to GCP_USER_ACCOUNT (admin / APIs)"
	@echo "  tf-bootstrap          Create the GCS bucket for Terraform state"
	@echo "  tf-init               terraform init"
	@echo "  tf-plan               terraform plan"
	@echo "  tf-apply              terraform apply"
	@echo "  tf-destroy            terraform destroy (stop GCP costs)"
	@echo "  kube-creds            Fetch GKE credentials into kubeconfig"
	@echo "  kafka-install         Install Bitnami Kafka (KRaft) via Helm"
	@echo "  kafka-topic           Create topic events (3 partitions) if missing"
	@echo "  kafka-status          Show Kafka pods / services / topic hint"
	@echo "  kafka-uninstall       Uninstall Kafka release (+ PVCs)"
	@echo "  ar-bootstrap          Create Artifact Registry repo for app images"
	@echo "  apps-build            Build producer/consumer images (linux/amd64)"
	@echo "  apps-push             Push images to Artifact Registry"
	@echo "  apps-deploy           Deploy producer + consumer to GKE"
	@echo "  apps-status           Show app pods"
	@echo "  apps-logs             Tail producer + consumer logs"
	@echo "  apps-undeploy         Delete producer + consumer deployments"
	@echo "  monitoring-install    Enable Kafka JMX + deploy Prometheus / kafka-exporter"
	@echo "  monitoring-status     Show monitoring pods and Prometheus targets hint"
	@echo "  monitoring-ui         Port-forward Prometheus UI to localhost:9090"
	@echo "  monitoring-query      Print sample PromQL for lag / throughput"
	@echo "  monitoring-uninstall  Remove Prometheus stack (keeps Kafka JMX sidecar)"

# Activate secrets/gcp-sa.json and select GCP_PROJECT_ID from .env
setup-gcp:
	@test -f .env || (echo "Missing .env — copy from .env.example and fill values"; exit 1)
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty in .env"; exit 1)
	@test -n "$(GOOGLE_APPLICATION_CREDENTIALS)" || (echo "GOOGLE_APPLICATION_CREDENTIALS is empty in .env"; exit 1)
	@test -f "$(GOOGLE_APPLICATION_CREDENTIALS)" || (echo "Missing key file: $(GOOGLE_APPLICATION_CREDENTIALS)"; exit 1)
	gcloud auth activate-service-account --key-file="$(GOOGLE_APPLICATION_CREDENTIALS)"
	gcloud config set project "$(GCP_PROJECT_ID)"
	@echo ""
	@echo "GCP setup OK"
	@echo "  account: $$(gcloud config get-value account 2>/dev/null)"
	@echo "  project: $$(gcloud config get-value project 2>/dev/null)"

# Deactivate SA auth: restore the human user account from .env
unset-gcp:
	@test -f .env || (echo "Missing .env — copy from .env.example and fill values"; exit 1)
	@test -n "$(GCP_USER_ACCOUNT)" || (echo "GCP_USER_ACCOUNT is empty in .env"; exit 1)
	gcloud config set account "$(GCP_USER_ACCOUNT)"
	@echo ""
	@echo "GCP unset OK (back to user account)"
	@echo "  account: $$(gcloud config get-value account 2>/dev/null)"
	@echo "  project: $$(gcloud config get-value project 2>/dev/null)"

# One-shot: GCS bucket for remote Terraform state (versioned, no public access)
tf-bootstrap:
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty — run with .env loaded or make setup-gcp"; exit 1)
	@if gcloud storage buckets describe "gs://$(TFSTATE_BUCKET)" --project="$(GCP_PROJECT_ID)" >/dev/null 2>&1; then \
		echo "Bucket gs://$(TFSTATE_BUCKET) already exists"; \
	else \
		gcloud storage buckets create "gs://$(TFSTATE_BUCKET)" \
			--project="$(GCP_PROJECT_ID)" \
			--location=europe-west1 \
			--uniform-bucket-level-access; \
		gcloud storage buckets update "gs://$(TFSTATE_BUCKET)" --versioning; \
		echo "Created gs://$(TFSTATE_BUCKET)"; \
	fi

tf-init:
	cd $(TF_DIR) && terraform init

tf-plan:
	cd $(TF_DIR) && terraform plan

tf-apply:
	cd $(TF_DIR) && terraform apply

tf-destroy:
	cd $(TF_DIR) && terraform destroy

# Fetch kubeconfig for the lab cluster (needs gke-gcloud-auth-plugin on PATH).
kube-creds:
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty — source .env or run make setup-gcp"; exit 1)
	gcloud container clusters get-credentials "$(CLUSTER_NAME)" \
		--zone "$(CLUSTER_ZONE)" \
		--project "$(GCP_PROJECT_ID)"

# Install Kafka (namespace + Helm release). Idempotent upgrade.
# --wait=hookOnly: don't block forever if the provisioning Job can't schedule on tiny nodes.
kafka-install:
	@test -f "$(KAFKA_VALUES)" || (echo "Missing $(KAFKA_VALUES)"; exit 1)
	kubectl create namespace "$(KAFKA_NS)" --dry-run=client -o yaml | kubectl apply -f -
	helm upgrade --install "$(KAFKA_RELEASE)" "$(KAFKA_CHART)" \
		--version "$(KAFKA_CHART_VERSION)" \
		--namespace "$(KAFKA_NS)" \
		--values "$(KAFKA_VALUES)" \
		--wait=hookOnly \
		--timeout 10m
	@echo "Waiting for broker Ready..."
	kubectl rollout status statefulset/$(KAFKA_RELEASE)-controller -n "$(KAFKA_NS)" --timeout=5m
	@$(MAKE) kafka-topic
	@$(MAKE) kafka-status

# Ensure topic "events" exists (3 partitions). Safe to re-run.
kafka-topic:
	kubectl exec -n "$(KAFKA_NS)" $(KAFKA_RELEASE)-controller-0 -c kafka -- \
		kafka-topics.sh --bootstrap-server localhost:9092 \
		--create --if-not-exists \
		--topic events --partitions 3 --replication-factor 1

kafka-status:
	@echo "=== pods ==="
	kubectl get pods -n "$(KAFKA_NS)" -o wide
	@echo ""
	@echo "=== services ==="
	kubectl get svc -n "$(KAFKA_NS)"
	@echo ""
	@echo "Bootstrap (in-cluster): $(KAFKA_RELEASE).$(KAFKA_NS).svc.cluster.local:9092"
	@echo "Topic: events (3 partitions) — created by the provisioning job if enabled"

kafka-uninstall:
	-helm uninstall "$(KAFKA_RELEASE)" --namespace "$(KAFKA_NS)"
	-kubectl delete pvc -n "$(KAFKA_NS)" -l app.kubernetes.io/instance="$(KAFKA_RELEASE)" --wait=false
	@echo "Kafka release removed (namespace $(KAFKA_NS) kept)."

# Artifact Registry repo for producer/consumer images.
ar-bootstrap:
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty"; exit 1)
	@if gcloud artifacts repositories describe "$(AR_REPO)" \
		--location="$(AR_REGION)" --project="$(GCP_PROJECT_ID)" >/dev/null 2>&1; then \
		echo "Artifact Registry $(AR_REPO) already exists"; \
	else \
		gcloud artifacts repositories create "$(AR_REPO)" \
			--repository-format=docker \
			--location="$(AR_REGION)" \
			--description="Kafka lab app images" \
			--project="$(GCP_PROJECT_ID)"; \
	fi
	gcloud auth configure-docker "$(AR_REGION)-docker.pkg.dev" --quiet

apps-build:
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty"; exit 1)
	docker build --platform linux/amd64 -t "$(PRODUCER_IMAGE)" producer
	docker build --platform linux/amd64 -t "$(CONSUMER_IMAGE)" consumer

apps-push: ar-bootstrap
	docker push "$(PRODUCER_IMAGE)"
	docker push "$(CONSUMER_IMAGE)"

apps-deploy:
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID is empty"; exit 1)
	kubectl apply -f k8s/apps/namespace.yaml
	sed "s|IMAGE_PLACEHOLDER|$(PRODUCER_IMAGE)|g" k8s/apps/producer.yaml | kubectl apply -f -
	sed "s|IMAGE_PLACEHOLDER|$(CONSUMER_IMAGE)|g" k8s/apps/consumer.yaml | kubectl apply -f -
	kubectl rollout status deployment/producer -n "$(APPS_NS)" --timeout=3m
	kubectl rollout status deployment/consumer -n "$(APPS_NS)" --timeout=3m
	@$(MAKE) apps-status

apps-status:
	kubectl get pods -n "$(APPS_NS)" -o wide
	@echo ""
	@echo "Logs: make apps-logs"

apps-logs:
	@echo "=== producer ==="
	-kubectl logs -n "$(APPS_NS)" -l app=producer --tail=20
	@echo ""
	@echo "=== consumer ==="
	-kubectl logs -n "$(APPS_NS)" -l app=consumer --tail=20

apps-undeploy:
	-kubectl delete -f k8s/apps/producer.yaml --ignore-not-found
	-kubectl delete -f k8s/apps/consumer.yaml --ignore-not-found
	@echo "Apps removed (namespace $(APPS_NS) kept)."

# Enable JMX sidecar on Kafka, then deploy kafka-exporter + Prometheus.
monitoring-install:
	@test -f "$(KAFKA_VALUES)" || (echo "Missing $(KAFKA_VALUES)"; exit 1)
	kubectl apply -f monitoring/namespace.yaml
	kubectl apply -f monitoring/jmx-configmap.yaml
	helm upgrade --install "$(KAFKA_RELEASE)" "$(KAFKA_CHART)" \
		--version "$(KAFKA_CHART_VERSION)" \
		--namespace "$(KAFKA_NS)" \
		--values "$(KAFKA_VALUES)" \
		--wait=hookOnly \
		--timeout 10m
	kubectl rollout status statefulset/$(KAFKA_RELEASE)-controller -n "$(KAFKA_NS)" --timeout=5m
	kubectl apply -f monitoring/kafka-jmx-exporter.yaml
	kubectl apply -f monitoring/kafka-exporter.yaml
	kubectl apply -f monitoring/prometheus.yaml
	kubectl rollout status deployment/kafka-exporter -n "$(MONITORING_NS)" --timeout=3m
	kubectl rollout status deployment/prometheus -n "$(MONITORING_NS)" --timeout=3m
	@$(MAKE) monitoring-status
	@$(MAKE) monitoring-query

monitoring-status:
	@echo "=== monitoring pods ==="
	kubectl get pods -n "$(MONITORING_NS)" -o wide
	@echo ""
	@echo "=== kafka containers (expect kafka + jmx-exporter) ==="
	-kubectl get pod -n "$(KAFKA_NS)" -l app.kubernetes.io/component=controller-eligible \
		-o jsonpath='{range .items[*]}{.metadata.name}{" => "}{range .spec.containers[*]}{.name}{" "}{end}{"\n"}{end}'
	@echo ""
	@echo "UI: make monitoring-ui   then open http://localhost:9090"

monitoring-ui:
	@echo "Prometheus UI → http://localhost:9090"
	@echo "Targets     → http://localhost:9090/targets"
	@echo "Try query   → kafka_consumergroup_lag"
	kubectl -n "$(MONITORING_NS)" port-forward svc/prometheus 9090:9090

monitoring-query:
	@echo "Sample PromQL (paste in Prometheus UI):"
	@echo "  # Consumer lag (health metric #1)"
	@echo "  kafka_consumergroup_lag{consumergroup=\"events-workers\",topic=\"events\"}"
	@echo ""
	@echo "  # Messages in / sec (broker, via JMX OneMinuteRate)"
	@echo "  kafka_server_brokertopicmetrics_messagesinpersec"
	@echo ""
	@echo "  # Topic offsets via kafka-exporter"
	@echo "  kafka_topic_partition_current_offset{topic=\"events\"}"

monitoring-uninstall:
	-kubectl delete -f monitoring/prometheus.yaml --ignore-not-found
	-kubectl delete -f monitoring/kafka-exporter.yaml --ignore-not-found
	-kubectl delete -f monitoring/kafka-jmx-exporter.yaml --ignore-not-found
	@echo "Prometheus stack removed. Re-run kafka-install with metrics.jmx.enabled=false to drop the sidecar."
