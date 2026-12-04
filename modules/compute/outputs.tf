output "instances" {
  description = "Per-node name, zone and internal IP."
  value = {
    for k, i in google_compute_instance.node : k => {
      id          = i.id
      zone        = i.zone
      internal_ip = i.network_interface[0].network_ip
      external_ip = try(i.network_interface[0].access_config[0].nat_ip, null)
      self_link   = i.self_link
    }
  }
}

output "instance_ids" {
  value = [for i in google_compute_instance.node : i.id]
}
