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

.PHONY: help setup-gcp unset-gcp tf-bootstrap tf-init tf-plan tf-apply tf-destroy

help:
	@echo "Targets:"
	@echo "  setup-gcp     Activate the local SA key and set the GCP project"
	@echo "  unset-gcp     Switch back to GCP_USER_ACCOUNT (admin / APIs)"
	@echo "  tf-bootstrap  Create the GCS bucket for Terraform state"
	@echo "  tf-init       terraform init"
	@echo "  tf-plan       terraform plan"
	@echo "  tf-apply      terraform apply"
	@echo "  tf-destroy    terraform destroy (stop GCP costs)"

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
