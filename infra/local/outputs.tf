output "api" {
  value = "http://localhost:${var.api_port}"
}

output "grafana" {
  value = "http://localhost:${var.grafana_port}"
}
