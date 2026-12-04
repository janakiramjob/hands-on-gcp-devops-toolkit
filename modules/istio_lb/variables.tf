variable "name_prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "zone" {
  description = "Zone the backend instances live in (all nodes share one zone today)."
  type        = string
}

variable "network_self_link" {
  type = string
}

variable "instance_self_links" {
  description = "Self-links of the nodes to put behind the LB (e.g. all 3 kubeadm nodes)."
  type        = list(string)
}

variable "http_node_port" {
  description = "NodePort the istio-ingressgateway Service maps its port 80 to."
  type        = number
  default     = 31410
}

variable "https_node_port" {
  description = "NodePort the istio-ingressgateway Service maps its port 443 to."
  type        = number
  default     = 32472
}

variable "health_check_node_port" {
  description = "NodePort the istio-ingressgateway Service maps its status port 15021 to."
  type        = number
  default     = 31805
}

variable "health_check_path" {
  type    = string
  default = "/healthz/ready"
}
