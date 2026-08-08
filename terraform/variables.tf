variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region for the cluster and network"
  type        = string
  default     = "europe-west1"
}

variable "zone" {
  description = "GCP zone for the zonal GKE cluster (cheaper for labs)"
  type        = string
  default     = "europe-west1-b"
}

variable "cluster_name" {
  description = "GKE cluster name"
  type        = string
  default     = "kafka-lab"
}

variable "node_count" {
  description = "Number of nodes in the pool (keep small for labs)"
  type        = number
  default     = 2
}

variable "machine_type" {
  description = "GCE machine type for nodes (e2-medium recommended: Kafka + system pods need ~4Gi)"
  type        = string
  default     = "e2-medium"
}

variable "disk_size_gb" {
  description = "Boot disk size per node (GB)"
  type        = number
  default     = 30
}

variable "network_name" {
  description = "VPC network name"
  type        = string
  default     = "kafka-lab-vpc"
}

variable "subnet_cidr" {
  description = "Primary subnet CIDR"
  type        = string
  default     = "10.10.0.0/20"
}

variable "pods_cidr" {
  description = "Secondary range for pods"
  type        = string
  default     = "10.20.0.0/16"
}

variable "services_cidr" {
  description = "Secondary range for services"
  type        = string
  default     = "10.30.0.0/20"
}
