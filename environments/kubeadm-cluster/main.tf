locals {
  network_tag = "${var.cluster_name}-node"
  install_script_path = (
    var.install_script_path != "" ? var.install_script_path :
    abspath("${path.module}/../../shell-scripts/kubeadm-install.sh")
  )

  nodes = {
    controlplane = { role = "control-plane", internal_ip = cidrhost(var.subnet_cidr, 10), machine_type = var.control_plane_machine_type }
    worker1      = { role = "worker", internal_ip = cidrhost(var.subnet_cidr, 11) }
    worker2      = { role = "worker", internal_ip = cidrhost(var.subnet_cidr, 12) }
    # Extra workers spread across other zones of the same region
    #worker3 = { role = "worker", internal_ip = cidrhost(var.subnet_cidr, 13), zone = var.worker3_zone }
    #worker4 = { role = "worker", internal_ip = cidrhost(var.subnet_cidr, 14), zone = var.worker4_zone }
  }
}

resource "google_project_service" "apis" {
  for_each = toset(["compute.googleapis.com", "iap.googleapis.com", "artifactregistry.googleapis.com"])

  service            = each.value
  disable_on_destroy = false
}

module "vpc" {
  source = "../../modules/vpc"
  name   = "${var.cluster_name}-vpc"

  depends_on = [google_project_service.apis]
}

module "subnet" {
  source        = "../../modules/subnets"
  name          = "${var.cluster_name}-subnet"
  region        = var.region
  network_id    = module.vpc.id
  ip_cidr_range = var.subnet_cidr
}

# Nodes now carry their own public IP (assign_public_ip on module "compute"),
# so they no longer need Cloud NAT for egress. Kept here, commented, in case
# we go back to private-only nodes later.
# module "nat" {
#   source     = "../../modules/nat"
#   name       = var.cluster_name
#   region     = var.region
#   network_id = module.vpc.id
# }

module "firewall" {
  source       = "../../modules/firewall"
  name_prefix  = var.cluster_name
  network_name = module.vpc.name

  rules = {
    allow-iap-ssh = {
      description   = "SSH from Google IAP TCP forwarding"
      source_ranges = ["35.235.240.0/20"]
      target_tags   = [local.network_tag]
      allow         = [{ protocol = "tcp", ports = ["22"] }]
    }
    allow-internal = {
      description   = "All traffic between cluster nodes and pods (SSH, API 6443, etcd, kubelet, CNI, NodePorts)"
      source_ranges = [var.subnet_cidr, var.pod_cidr]
      target_tags   = [local.network_tag]
      allow = [
        { protocol = "tcp" },
        { protocol = "udp" },
        { protocol = "icmp" },
        { protocol = "ipip" },
      ]
    }
    allow-istio-ingress = {
      description   = "istio-ingressgateway NodePorts, reachable directly on each node's public IP (no LB in front)"
      source_ranges = ["0.0.0.0/0"]
      target_tags   = [local.network_tag]
      allow = [
        { protocol = "tcp", ports = [tostring(var.istio_http_node_port), tostring(var.istio_https_node_port)] },
      ]
    }
    allow-iap-dashboards = {
      description   = "IAP TCP forwarding to Istio dashboards/ports run ad hoc on the control plane (Kiali, Grafana, etc.)"
      source_ranges = ["35.235.240.0/20"]
      target_tags   = [local.network_tag]
      allow = [
        { protocol = "tcp", ports = ["20000-20010"] },
      ]
    }
  }
}

module "node_sa" {
  source       = "../../modules/service_account"
  project_id   = var.project_id
  account_id   = "${var.cluster_name}-node"
  display_name = "kubeadm cluster nodes"
  roles = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    # GCP PD CSI driver (runs on the nodes) creates/attaches/deletes persistent disks
    "roles/compute.storageAdmin",
  ]
}

# PD CSI needs to act as the node SA when attaching disks to instances
resource "google_service_account_iam_member" "node_sa_self_user" {
  service_account_id = "projects/${var.project_id}/serviceAccounts/${module.node_sa.email}"
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${module.node_sa.email}"
}

# Upload/download access to the same bucket that holds the Terraform state
resource "google_storage_bucket_iam_member" "node_bucket_access" {
  bucket = var.state_bucket
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${module.node_sa.email}"
}

module "compute" {
  source = "../../modules/compute"

  region                = var.region
  zone                  = var.zone
  subnet_id             = module.subnet.id
  nodes                 = local.nodes
  machine_type          = var.machine_type
  image                 = var.image
  assign_public_ip      = true
  disk_size_gb          = var.disk_size_gb
  network_tags          = [local.network_tag]
  labels                = { cluster = var.cluster_name }
  service_account_email = module.node_sa.email

  depends_on = [module.firewall]
}

module "kubeadm_bootstrap" {
  source = "../../modules/kubeadm_bootstrap"

  project_id          = var.project_id
  zone                = var.zone
  control_plane       = "controlplane"
  workers             = ["worker1", "worker2"]
  node_ips            = { for k, v in local.nodes : k => v.internal_ip }
  node_zones          = { for k, v in local.nodes : k => try(v.zone, var.zone) }
  instance_ids        = module.compute.instance_ids
  install_script_path = local.install_script_path
  k8s_minor           = var.k8s_minor
  pod_cidr            = var.pod_cidr
  service_cidr        = var.service_cidr
  calico_version      = var.calico_version

  depends_on = [module.firewall]
}

# ---------------------------------------------------------------- Kafka/KEDA lab
# Out of scope for now: this env only launches VMs and installs kubeadm.
# resource "google_artifact_registry_repository" "apps" {
#   repository_id = var.registry_repository
#   location      = var.region
#   format        = "DOCKER"
#   description   = "Images for the Kafka + KEDA demo"
#
#   depends_on = [google_project_service.apis]
# }
#
# # Nodes pull via the in-cluster token refresher (node SA, no keys)
# resource "google_artifact_registry_repository_iam_member" "node_reader" {
#   project    = var.project_id
#   location   = google_artifact_registry_repository.apps.location
#   repository = google_artifact_registry_repository.apps.repository_id
#   role       = "roles/artifactregistry.reader"
#   member     = "serviceAccount:${module.node_sa.email}"
# }
#
# module "kafka_lab" {
#   source = "../../modules/kafka_lab"
#
#   project_id          = var.project_id
#   zone                = var.zone
#   region              = var.region
#   bootstrap_id        = module.kubeadm_bootstrap.bootstrap_id
#   registry_repository = google_artifact_registry_repository.apps.repository_id
#   build_app_image     = var.build_app_image
#
#   depends_on = [google_artifact_registry_repository_iam_member.node_reader]
# }
