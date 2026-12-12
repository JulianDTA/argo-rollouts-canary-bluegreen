# Envía N peticiones a la API y cuenta qué versión responde y cuántas fallan.
param(
    [string]$Url = 'http://localhost:30180',
    [int]$Peticiones = 200
)
$respuestas = curl.exe -s "$Url/api/version?n=[1-$Peticiones]" | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }
"$($respuestas.Count) peticiones a $Url"
$respuestas | Group-Object version | Sort-Object Name | ForEach-Object {
    $err  = @($_.Group | Where-Object estado -eq 'error').Count
    $pods = @($_.Group.pod | Sort-Object -Unique).Count
    '  {0}: {1,4} peticiones ({2,5:N1} %)   Pods que responden: {3}   errores HTTP 500: {4}' -f `
        $_.Name, $_.Count, (100 * $_.Count / $respuestas.Count), $pods, $err
}
