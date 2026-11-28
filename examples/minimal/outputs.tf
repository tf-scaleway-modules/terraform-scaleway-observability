output "data_sources" {
  description = "Custom data sources, with their push URLs."
  value       = module.observability.data_sources
}

output "tokens" {
  description = "Tokens and the Secret Manager reference of their keys."
  value       = module.observability.tokens
}
