# Ejecuta la demostración completa y guarda la salida en evidencias\ y las capturas en capturas\.
#   .\scripts\demo.ps1                     todo
#   .\scripts\demo.ps1 -Parte canary       solo canary
#   .\scripts\demo.ps1 -Parte bluegreen    solo blue-green
param([ValidateSet('todo', 'canary', 'bluegreen')][string]$Parte = 'todo')

$raiz = Split-Path $PSScriptRoot
Set-Location $raiz
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ns = 'taller-argo'
$script:evidencia = $null

function Escribir($texto) {
    Write-Host $texto
    [IO.File]::AppendAllText($script:evidencia, "$texto`n", (New-Object Text.UTF8Encoding $false))
}
function Paso($nombre, $titulo) {
    $script:evidencia = "$raiz\evidencias\$nombre.txt"
    if (Test-Path $script:evidencia) { Remove-Item $script:evidencia }
    Escribir "### $titulo"
}
# Muestra el comando, lo ejecuta y guarda su salida tal cual
function Ejecutar($comando) {
    Escribir "PS> $comando"
    Invoke-Expression "$comando 2>&1" | ForEach-Object { Escribir "$_".TrimEnd() }
    Escribir ''
}
function Nota($texto) { Escribir "# [$(Get-Date -Format HH:mm:ss)] $texto"; Escribir '' }

# Espera a que una condición se cumpla; si no, detiene la demo (no se guarda evidencia falsa)
function Esperar($que, [scriptblock]$condicion, $segundos = 600) {
    $limite = (Get-Date).AddSeconds($segundos)
    while (-not (& $condicion)) {
        if ((Get-Date) -gt $limite) { throw "Tiempo agotado esperando: $que" }
        Start-Sleep 1
    }
}
function Estado($rollout) { kubectl -n $ns get rollout $rollout -o json | ConvertFrom-Json }
function PodsListos($rollout, $n) {
    $pods = @((kubectl -n $ns get pods -l "app=$rollout" -o json | ConvertFrom-Json).items)
    $listos = @($pods | Where-Object { -not $_.metadata.deletionTimestamp -and $_.status.containerStatuses[0].ready })
    $pods.Count -eq $n -and $listos.Count -eq $n
}
function EsperarPausa($paso) {
    Esperar "pausa en el paso $paso" {
        $s = (Estado 'app-canary').status
        $s.phase -eq 'Paused' -and $s.currentStepIndex -eq $paso -and (PodsListos 'app-canary' 5)
    }
}
function EsperarSano($rollout, $pods, $imagen) {
    Esperar "$rollout Healthy con $imagen" {
        $r = Estado $rollout
        $r.status.phase -eq 'Healthy' -and $r.spec.template.spec.containers[0].image -like "*:$imagen" -and
        "$($r.status.observedGeneration)" -eq "$($r.metadata.generation)" -and (PodsListos $rollout $pods)
    }
}
function Capturar($url, $nombre, $ancho = 1100, $alto = 520) {
    node "$PSScriptRoot\captura.mjs" $url "$raiz\capturas\$nombre.png" 7 $ancho $alto
    if ($LASTEXITCODE) { Write-Warning "No se pudo capturar $nombre" }
}
function CapturarPanel($rollout, $nombre) {
    Capturar "http://localhost:3100/rollouts/rollout/$ns/$rollout" $nombre 1300 900
}

$puerto = Start-Process kubectl -PassThru -WindowStyle Hidden -ArgumentList `
    '-n argo-rollouts port-forward svc/argo-rollouts-dashboard 3100:3100'
try {
    New-Item -ItemType Directory -Force evidencias, capturas | Out-Null

    Paso '01-entorno' 'Cluster, controlador de Argo Rollouts e imágenes v1, v2 y v3'
    Ejecutar 'kubectl get nodes'
    Ejecutar 'kubectl -n argo-rollouts get deployments,pods'
    Ejecutar '.\scripts\argo.ps1 version'
    Ejecutar 'docker images taller-argo-rollouts'

    if ($Parte -ne 'bluegreen') {
        # ---------------------------------------------------------------- CANARY
        Paso '02-canary-v1' 'Canary: despliegue inicial de v1 con un Rollout'
        Ejecutar 'kubectl apply -f k8s/00-namespace.yaml'
        Ejecutar 'kubectl apply -f k8s/canary/'
        EsperarSano 'app-canary' 5 'v1'
        Ejecutar 'kubectl -n taller-argo get rollouts,deployments,replicasets,services'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        Capturar 'http://localhost:30180' 'app-canary-v1'

        Paso '03-canary-20' 'Canary: v2 recibe el 20 % y el Rollout espera una promoción manual'
        Ejecutar '.\scripts\argo.ps1 set image app-canary app=taller-argo-rollouts:v2'
        EsperarPausa 1
        Nota 'pausa sin duración: no avanza hasta que alguien promueve'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        Capturar 'http://localhost:30180' 'app-canary-20'
        CapturarPanel 'app-canary' 'panel-canary-20'

        Paso '04-canary-40' 'Canary: promoción manual al 40 % y pausa de 2 minutos'
        Ejecutar '.\scripts\argo.ps1 promote app-canary'
        EsperarPausa 3
        Nota 'empieza la pausa de 2 min (validación manual)'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'

        Paso '05-canary-60' 'Canary: al terminar los 2 minutos avanza solo al 60 %'
        EsperarPausa 5
        Nota 'la pausa anterior ha vencido y el peso ha subido sin intervención'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        Capturar 'http://localhost:30180' 'app-canary-60'

        Paso '06-canary-80' 'Canary: v2 validada antes de tiempo, se promueve a mano al 80 %'
        Ejecutar '.\scripts\argo.ps1 promote app-canary'
        EsperarPausa 7
        Nota 'última pausa sin duración antes del 100 %'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'

        Paso '07-canary-100' 'Canary: promoción final, v2 pasa a ser la versión estable'
        Ejecutar '.\scripts\argo.ps1 promote app-canary'
        EsperarSano 'app-canary' 5 'v2'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        Capturar 'http://localhost:30180' 'app-canary-100'

        Paso '08-canary-fallo' 'Canary: se publica v3, que tiene un fallo (50 % de HTTP 500)'
        Ejecutar '.\scripts\argo.ps1 set image app-canary app=taller-argo-rollouts:v3'
        EsperarPausa 1
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        Capturar 'http://localhost:30180' 'app-canary-fallo'
        CapturarPanel 'app-canary' 'panel-canary-fallo'

        Paso '09-canary-rollback' 'Canary: rollback con abort y undo'
        Nota 'abort: todo el tráfico vuelve a la versión estable (v2)'
        Ejecutar '.\scripts\argo.ps1 abort app-canary'
        Esperar 'abort completado' { (Estado 'app-canary').status.phase -eq 'Degraded' -and (PodsListos 'app-canary' 5) -and
            @(kubectl -n $ns get pods -l app=app-canary -o jsonpath='{.items[*].spec.containers[0].image}') -notmatch 'v3' }
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30180'
        CapturarPanel 'app-canary' 'panel-canary-abort'
        Nota 'undo: la especificación vuelve a v2 y el Rollout queda Healthy'
        Ejecutar '.\scripts\argo.ps1 undo app-canary'
        EsperarSano 'app-canary' 5 'v2'
        Ejecutar '.\scripts\argo.ps1 get rollout app-canary --no-color'
        Capturar 'http://localhost:30180' 'app-canary-rollback'

        Paso '10-canary-eventos' 'Canary: estado final y eventos'
        Ejecutar '.\scripts\argo.ps1 list rollouts'
        Ejecutar 'kubectl -n taller-argo get replicasets -o wide'
        Ejecutar 'kubectl -n taller-argo get events --field-selector involvedObject.name=app-canary --sort-by=.lastTimestamp'
    }

    if ($Parte -ne 'canary') {
        # ------------------------------------------------------------ BLUE-GREEN
        Paso '11-bluegreen-v1' 'Blue-Green: despliegue inicial de v1'
        Ejecutar 'kubectl apply -f k8s/00-namespace.yaml'
        Ejecutar 'kubectl apply -f k8s/blue-green/'
        EsperarSano 'app-bluegreen' 2 'v1'
        Ejecutar '.\scripts\argo.ps1 get rollout app-bluegreen --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30181'

        Paso '12-bluegreen-preview' 'Blue-Green: v2 arranca en preview, los usuarios siguen en v1'
        Ejecutar '.\scripts\argo.ps1 set image app-bluegreen app=taller-argo-rollouts:v2'
        Esperar 'v2 en preview' { (Estado 'app-bluegreen').status.phase -eq 'Paused' -and (PodsListos 'app-bluegreen' 4) }
        Ejecutar '.\scripts\argo.ps1 get rollout app-bluegreen --no-color'
        Ejecutar 'kubectl -n taller-argo get services -o wide'
        Nota 'usuarios (Service activo)'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30181'
        Nota 'validación (Service de preview)'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30182'
        Capturar 'http://localhost:30181' 'app-bluegreen-activo-v1'
        Capturar 'http://localhost:30182' 'app-bluegreen-preview-v2'
        CapturarPanel 'app-bluegreen' 'panel-bluegreen-preview'

        Paso '13-bluegreen-promocion' 'Blue-Green: promoción manual, el 100 % pasa a v2 de golpe'
        $verde = (Estado 'app-bluegreen').status.blueGreen.previewSelector
        Ejecutar '.\scripts\argo.ps1 promote app-bluegreen'
        Esperar 'Service activo en v2' { (Estado 'app-bluegreen').status.blueGreen.activeSelector -eq $verde -and
            (Estado 'app-bluegreen').status.phase -eq 'Healthy' }
        Start-Sleep 3
        Ejecutar '.\scripts\argo.ps1 get rollout app-bluegreen --no-color'
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30181'
        Capturar 'http://localhost:30181' 'app-bluegreen-activo-v2'

        Paso '14-bluegreen-fallo' 'Blue-Green: v3 (con el fallo) llega a los usuarios'
        Ejecutar '.\scripts\argo.ps1 set image app-bluegreen app=taller-argo-rollouts:v3'
        Esperar 'v3 en preview' { $s = (Estado 'app-bluegreen').status
            $s.phase -eq 'Paused' -and $s.blueGreen.previewSelector -ne $verde -and
            @(kubectl -n $ns get pods -l "rollouts-pod-template-hash=$($s.blueGreen.previewSelector)" -o jsonpath='{.items[*].status.containerStatuses[0].ready}') -eq 'true true' }
        $malo = (Estado 'app-bluegreen').status.blueGreen.previewSelector
        Nota 'se promueve a propósito sin validar el preview, para simular el incidente'
        Ejecutar '.\scripts\argo.ps1 promote app-bluegreen'
        Esperar 'Service activo en v3' { (Estado 'app-bluegreen').status.blueGreen.activeSelector -eq $malo }
        Start-Sleep 3
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30181'
        Capturar 'http://localhost:30181' 'app-bluegreen-fallo'

        Paso '15-bluegreen-rollback' 'Blue-Green: rollback inmediato a v2'
        Nota 'los Pods de v2 siguen encendidos (scaleDownDelaySeconds): solo hay que cambiar el Service'
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        Ejecutar '.\scripts\argo.ps1 undo app-bluegreen'
        Esperar 'Service activo en v2' { (Estado 'app-bluegreen').status.blueGreen.activeSelector -eq $verde }
        Nota ('el Service activo vuelve a apuntar a v2 {0:N1} s después de lanzar undo' -f $reloj.Elapsed.TotalSeconds)
        Start-Sleep 3
        Ejecutar '.\scripts\medir-trafico.ps1 -Url http://localhost:30181'
        Ejecutar '.\scripts\argo.ps1 get rollout app-bluegreen --no-color'
        Capturar 'http://localhost:30181' 'app-bluegreen-rollback'
        CapturarPanel 'app-bluegreen' 'panel-bluegreen-rollback'

        Paso '16-bluegreen-eventos' 'Blue-Green: estado final y eventos'
        Ejecutar '.\scripts\argo.ps1 list rollouts'
        Ejecutar 'kubectl -n taller-argo get replicasets -o wide'
        Ejecutar 'kubectl -n taller-argo get events --field-selector involvedObject.name=app-bluegreen --sort-by=.lastTimestamp'
    }

}
finally { if (-not $puerto.HasExited) { Stop-Process -Id $puerto.Id } }
