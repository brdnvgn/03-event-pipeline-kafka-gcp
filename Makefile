# Load local secrets (gitignored). Does not touch ~/.zshrc.
ifneq (,$(wildcard .env))
include .env
export
endif

.PHONY: help setup-gcp unset-gcp

help:
	@echo "Targets:"
	@echo "  setup-gcp  Activate the local SA key and set the GCP project"
	@echo "  unset-gcp  Switch back to GCP_USER_ACCOUNT (admin / APIs)"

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
