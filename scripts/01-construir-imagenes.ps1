# Construye las tres imágenes y las carga en los nodos del cluster kind actual.
# (equivale a "kind load docker-image", pero no necesita tener kind instalado)
$ErrorActionPreference = 'Stop'
$raiz   = Split-Path $PSScriptRoot
$imagen = 'taller-argo-rollouts'
$versiones = @(
    @{ Version = 'v1'; Color = '#2563eb'; Fallo = ''   }   # azul
    @{ Version = 'v2'; Color = '#15803d'; Fallo = ''   }   # verde
    @{ Version = 'v3'; Color = '#b45309'; Fallo = '50' }   # naranja, 50 % de errores
)

foreach ($v in $versiones) {
    docker build -q -t "${imagen}:$($v.Version)" `
        --build-arg "VERSION=$($v.Version)" --build-arg "COLOR=$($v.Color)" --build-arg "FALLO=$($v.Fallo)" `
        "$raiz\app"
    if ($LASTEXITCODE) { throw "Fallo al construir $($v.Version)" }
}

$tar = Join-Path $env:TEMP 'taller-argo-rollouts.tar'
docker save -o $tar "${imagen}:v1" "${imagen}:v2" "${imagen}:v3"
if ($LASTEXITCODE) { throw 'Fallo en docker save' }

foreach ($nodo in (kubectl get nodes -o name) -replace '^node/') {
    docker cp -q $tar "${nodo}:/taller.tar"
    docker exec $nodo ctr -n k8s.io images import /taller.tar
    if ($LASTEXITCODE) { throw "Fallo al importar en $nodo" }
    docker exec $nodo rm /taller.tar
}
Remove-Item $tar
