output "external_ip" {
  value = google_compute_address.ingress.address
}

output "http_url" {
  value = "http://${google_compute_address.ingress.address}:${var.http_node_port}"
}

output "https_url" {
  value = "https://${google_compute_address.ingress.address}:${var.https_node_port}"
}
