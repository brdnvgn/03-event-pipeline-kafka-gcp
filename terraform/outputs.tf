output "cluster_name" {
  description = "GKE cluster name"
  value       = google_container_cluster.primary.name
}

output "cluster_location" {
  description = "Zone of the cluster"
  value       = google_container_cluster.primary.location
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint"
  value       = google_container_cluster.primary.endpoint
  sensitive   = true
}

output "network" {
  description = "VPC network name"
  value       = google_compute_network.vpc.name
}

output "subnet" {
  description = "Subnet name"
  value       = google_compute_subnetwork.subnet.name
}

output "get_credentials_command" {
  description = "Configure kubectl for this cluster"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --zone ${google_container_cluster.primary.location} --project ${var.project_id}"
}
