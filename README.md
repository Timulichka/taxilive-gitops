# taxilive-gitops

Бажаний стан середовищ застосунку [TaxiLive](https://github.com/Timulichka/taxilive) для Argo CD
(підхід GitOps, етап 3 плану з ЛР1 курсу «Основи DevOps»).

Код сервісів і Helm-чарт лежать у репозиторії `taxilive`, а тут лише те, що відрізняє середовища:
значення чарту та опис застосунків Argo CD. Кластер сам забирає зміни з Git (pull-модель),
тому CI не потребує доступу до Kubernetes.

```
apps/taxilive-dev.yaml     Application Argo CD: чарт із taxilive + значення з envs/dev
envs/dev/values.yaml       значення для dev (тег образів, хост Ingress)
platform/                  базові об'єкти кластера: ClusterIssuer cert-manager, налаштування Argo CD для dev
```

## Як оновлюється dev

1. Pull request у `taxilive` проходить CI і зливається в `main`.
2. CI збирає образи, сканує їх Trivy і публікує в GHCR з тегом git SHA.
3. Завдання `deploy-dev` записує цей SHA в `envs/dev/values.yaml` і робить коміт сюди
   (доступ на запис - deploy key з правом write, приватний ключ зберігається
   в секреті `GITOPS_DEPLOY_KEY` репозиторію `taxilive`).
4. Argo CD помічає новий коміт, рендерить чарт і виконує поетапне оновлення (rolling update).

Відкат: `git revert` коміту з тегом у цьому репозиторії, Argo CD поверне попередню версію.

## Початкове налаштування кластера (dev, minikube)

```bash
kubectl apply -f platform/cluster-issuer.yaml
kubectl apply -n argocd -f platform/argocd-cm.yaml -f platform/argocd-rbac-cm.yaml -f platform/argocd-cmd-params-cm.yaml
kubectl apply -f apps/taxilive-dev.yaml
```

Secret `taxilive-secrets` (ключі `POSTGRES_PASSWORD`, `JWT_SECRET`) створюється в namespace
`taxilive-dev` вручну і в Git не зберігається; на етапі 5 його замінить External Secrets Operator.
