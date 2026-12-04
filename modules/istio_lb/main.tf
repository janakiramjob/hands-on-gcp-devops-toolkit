# External passthrough Network Load Balancer for istio-ingressgateway.
#
# Backends keep their internal-only IPs (GCP delivers LB traffic to them
# directly, same mechanism Cloud NAT's `can_ip_forward` already relies on) -
# only this forwarding rule's IP is public. No change to existing nodes,
# subnets or the VPC is required.

resource "google_compute_instance_group" "nodes" {
  name      = "${var.name_prefix}-istio-nodes"
  zone      = var.zone
  network   = var.network_self_link
  instances = var.instance_self_links
}

resource "google_compute_region_health_check" "ingressgateway" {
  name   = "${var.name_prefix}-istio-ingress-hc"
  region = var.region

  http_health_check {
    port         = var.health_check_node_port
    request_path = var.health_check_path
  }
}

resource "google_compute_region_backend_service" "ingressgateway" {
  name                  = "${var.name_prefix}-istio-ingress-be"
  region                = var.region
  protocol              = "TCP"
  load_balancing_scheme = "EXTERNAL"
  health_checks         = [google_compute_region_health_check.ingressgateway.self_link]

  backend {
    group          = google_compute_instance_group.nodes.self_link
    balancing_mode = "CONNECTION"
  }
}

resource "google_compute_address" "ingress" {
  name   = "${var.name_prefix}-istio-ingress-ip"
  region = var.region
}

resource "google_compute_forwarding_rule" "ingressgateway" {
  name                  = "${var.name_prefix}-istio-ingress-fr"
  region                = var.region
  ip_address            = google_compute_address.ingress.address
  ip_protocol           = "TCP"
  load_balancing_scheme = "EXTERNAL"
  ports                 = [tostring(var.http_node_port), tostring(var.https_node_port)]
  backend_service       = google_compute_region_backend_service.ingressgateway.self_link
}
