# taxilive-gitops

Бажаний стан середовищ застосунку [TaxiLive](https://github.com/Timulichka/taxilive) для Argo CD
(підхід GitOps, етап 3 плану з ЛР1 курсу «Основи DevOps»).

Код сервісів і Helm-чарт лежать у репозиторії `taxilive`, а тут лише те, що відрізняє середовища:
значення чарту, опис застосунків Argo CD і посилання на секрети. Кластер сам забирає зміни з Git
(pull-модель), тому CI не потребує доступу до Kubernetes.

```
apps/taxilive-dev.yaml          Application Argo CD: чарт із taxilive + значення і секрети з envs/dev
envs/dev/values.yaml            значення для dev (тег образів, хост Ingress)
envs/dev/external-secrets/      ServiceAccount, SecretStore (Vault) і ExternalSecret taxilive-secrets
platform/                       базові об'єкти кластера: ClusterIssuer cert-manager, налаштування Argo CD
platform/vault/                 політика Vault для ролі taxilive-eso
```

## Як оновлюється dev

1. Pull request у `taxilive` проходить CI і зливається в `main`.
2. CI збирає образи, сканує їх Trivy і публікує в GHCR з тегом git SHA.
3. Завдання `deploy-dev` записує цей SHA в `envs/dev/values.yaml` і робить коміт сюди
   (доступ на запис - deploy key з правом write, приватний ключ зберігається
   в секреті `GITOPS_DEPLOY_KEY` репозиторію `taxilive`).
4. Argo CD помічає новий коміт, рендерить чарт і виконує поетапне оновлення (rolling update).

Відкат: `git revert` коміту з тегом у цьому репозиторії, Argo CD поверне попередню версію.

## Секрети (етап 4, ADR-0006 у репозиторії taxilive)

Значення секретів у Git не зберігаються. Secret `taxilive-secrets` (ключі `POSTGRES_PASSWORD`,
`JWT_SECRET`) створює External Secrets Operator з запису `secret/taxilive/dev` у HashiCorp Vault:

- `SecretStore vault` входить у Vault методом `kubernetes` від імені ServiceAccount `taxilive-eso`
  (роль Vault `taxilive-eso`, політика `taxilive-dev-read` лише на читання цього запису);
- `ExternalSecret taxilive-secrets` оновлює Secret раз на годину, Secret належить ExternalSecret
  (`creationPolicy: Owner`) і видаляється разом з ним.

У prod той самий ExternalSecret працюватиме із `SecretStore` провайдера AWS Secrets Manager,
тому чарт і код сервісів не змінюються.

## Початкове налаштування кластера (dev, minikube)

```bash
kubectl apply -f platform/cluster-issuer.yaml
kubectl apply -n argocd -f platform/argocd-cm.yaml -f platform/argocd-rbac-cm.yaml -f platform/argocd-cmd-params-cm.yaml

# Vault (dev-режим) і External Secrets Operator
helm install vault hashicorp/vault --set server.dev.enabled=true
helm install external-secrets external-secrets/external-secrets -n external-secrets --create-namespace
kubectl exec vault-0 -- vault auth enable kubernetes
kubectl exec vault-0 -- sh -c 'vault write auth/kubernetes/config kubernetes_host=https://$KUBERNETES_PORT_443_TCP_ADDR:443'
kubectl exec -i vault-0 -- vault policy write taxilive-dev-read - < platform/vault/taxilive-dev-read.hcl
kubectl exec vault-0 -- vault write auth/kubernetes/role/taxilive-eso \
  bound_service_account_names=taxilive-eso bound_service_account_namespaces=taxilive-dev \
  policies=taxilive-dev-read ttl=1h
kubectl exec -i vault-0 -- vault kv put secret/taxilive/dev - < secrets.json   # файл не в Git

kubectl apply -f apps/taxilive-dev.yaml
```
