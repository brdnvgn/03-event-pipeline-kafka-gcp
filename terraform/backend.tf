# Remote state in GCS. Create the bucket once with:
#   make tf-bootstrap
#
# Then init with:
#   make tf-init

terraform {
  backend "gcs" {
    bucket = "test-kafka-504912-tfstate"
    prefix = "gke"
  }
}
