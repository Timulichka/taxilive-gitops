# Політика Vault для ролі taxilive-eso: лише читання секретів dev-середовища TaxiLive
path "secret/data/taxilive/dev" {
  capabilities = ["read"]
}
