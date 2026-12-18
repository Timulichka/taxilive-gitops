# taxilive-gitops

Бажаний стан середовищ застосунку [TaxiLive](https://github.com/Timulichka/taxilive) для Argo CD
(підхід GitOps, етапи 3-5 плану з ЛР1 курсу «Основи DevOps»).

Код сервісів і Helm-чарт лежать у репозиторії `taxilive`, а тут лише те, що відрізняє середовища:
значення чарту, опис застосунків Argo CD і посилання на секрети. Кластер сам забирає зміни з Git
(pull-модель), тому CI не потребує доступу до Kubernetes.

```
apps/taxilive-dev.yaml          Application Argo CD: чарт із taxilive + значення і секрети з envs/dev
apps/taxilive-prod.yaml         Application Argo CD для production (простір taxilive-prod)
envs/dev/values.yaml            значення для dev (тег образів, хост Ingress, метрики і трейси)
envs/dev/external-secrets/      ServiceAccount, SecretStore (Vault) і ExternalSecret taxilive-secrets
envs/prod/values.yaml           значення для prod: версія релізу, Argo Rollouts (canary), синтетичне навантаження
envs/prod/external-secrets/     ті самі об'єкти ESO для prod (окремий запис і роль Vault)
platform/                       базові об'єкти кластера: ClusterIssuer cert-manager, налаштування Argo CD
platform/vault/                 політики Vault для ролей taxilive-eso (dev) і taxilive-eso-prod
```

## Як оновлюється dev

1. Pull request у `taxilive` проходить CI і зливається в `main`.
2. CI збирає образи, сканує їх Trivy і публікує в GHCR з тегом git SHA.
3. Завдання `deploy-dev` записує цей SHA в `envs/dev/values.yaml` і робить коміт сюди
   (доступ на запис - deploy key з правом write, приватний ключ зберігається
   в секреті `GITOPS_DEPLOY_KEY` репозиторію `taxilive`).
4. Argo CD помічає новий коміт, рендерить чарт і виконує поетапне оновлення (rolling update).

Відкат: `git revert` коміту з тегом у цьому репозиторії, Argo CD поверне попередню версію.

## Як оновлюється production (етап 5, ADR-0009)

1. У `taxilive` створюється тег `vX.Y.Z` на коміті з `main`; workflow Release присвоює тег версії
   тим самим образам, що пройшли CI.
2. Завдання `deploy-production` чекає ручного затвердження в GitHub Environment `production`, після
   чого записує версію в `envs/prod/values.yaml` і робить коміт сюди.
3. Argo CD синхронізує `taxilive-prod`; Python-сервіси там - `Rollout` Argo Rollouts: 50% Pod нової
   версії, аналіз метрик Prometheus (частка 5xx і p95 нових Pod), далі 100% або автоматичний відкат.

Відкат завершеного релізу: `git revert` коміту `prod: taxilive vX.Y.Z`.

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

# production (етап 5): окремий запис, політика і роль Vault, застосунок Argo CD
kubectl exec -i vault-0 -- vault policy write taxilive-prod-read - < platform/vault/taxilive-prod-read.hcl
kubectl exec vault-0 -- vault write auth/kubernetes/role/taxilive-eso-prod \
  bound_service_account_names=taxilive-eso bound_service_account_namespaces=taxilive-prod \
  policies=taxilive-prod-read ttl=1h
kubectl exec -i vault-0 -- vault kv put secret/taxilive/prod - < secrets-prod.json   # файл не в Git
kubectl apply -f apps/taxilive-prod.yaml
```
