# Atajo para el CLI de Argo Rollouts que corre en el Pod del dashboard.
#   .\scripts\argo.ps1 get rollout app-canary
# equivale a
#   kubectl argo rollouts get rollout app-canary -n taller-argo
kubectl -n argo-rollouts exec deploy/argo-rollouts-dashboard -- kubectl-argo-rollouts -n taller-argo @args
