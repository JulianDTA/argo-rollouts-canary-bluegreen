# Instala en el cluster el controlador de Argo Rollouts y su dashboard oficial.
# La imagen del dashboard incluye el CLI "kubectl-argo-rollouts"; scripts/argo.ps1 lo
# ejecuta dentro del cluster, así que no hay que instalar el plugin en Windows.
$version = 'v1.11.0'
$base    = "https://github.com/argoproj/argo-rollouts/releases/download/$version"

kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f -
foreach ($manifiesto in 'install.yaml', 'dashboard-install.yaml') {
    # --server-side: los CRD son demasiado grandes para la anotación de "kubectl apply" normal.
    # Se reintenta porque en un cluster pequeño el API server puede dar timeout con los CRD.
    foreach ($intento in 1..5) {
        kubectl apply --server-side -n argo-rollouts -f "$base/$manifiesto"
        if ($LASTEXITCODE -eq 0) { break }
        if ($intento -eq 5) { throw "No se pudo aplicar $manifiesto" }
        Start-Sleep 10
    }
}
# Con una sola réplica no hace falta elegir líder. Si se deja activo, un pico de carga que
# retrase el API server más de 10 s hace que el controlador pierda el lease y se reinicie.
kubectl -n argo-rollouts patch deployment argo-rollouts --type=strategic -p `
    '{\"spec\":{\"template\":{\"spec\":{\"containers\":[{\"name\":\"argo-rollouts\",\"args\":[\"--leader-elect=false\"]}]}}}}'
kubectl -n argo-rollouts rollout status deployment/argo-rollouts --timeout=300s
kubectl -n argo-rollouts rollout status deployment/argo-rollouts-dashboard --timeout=300s
& "$PSScriptRoot\argo.ps1" version
