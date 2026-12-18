# Політика Vault для ролі taxilive-eso-prod: лише читання секретів production-середовища TaxiLive
path "secret/data/taxilive/prod" {
  capabilities = ["read"]
}
