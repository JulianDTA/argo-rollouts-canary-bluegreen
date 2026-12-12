# Solo hace falta si el cluster kind NO se creó con kind-cluster.yaml.
# Publica los NodePort 30180-30182 en localhost con un contenedor nginx (proxy TCP)
# conectado a la red "kind". No se usa "kubectl port-forward" porque fija la conexión
# a un único Pod y el reparto del canary no se vería.
$ErrorActionPreference = 'Stop'
$nodo = docker ps --filter 'label=io.x-k8s.kind.role=control-plane' --format '{{.Names}}' | Select-Object -First 1
$conf = 'events{} stream{ ' + ((30180..30182 | ForEach-Object { "server{listen $_; proxy_pass ${nodo}:$_;}" }) -join ' ') + ' }'
if (docker ps -aq --filter 'name=^taller-argo-puertos$') { docker rm -f taller-argo-puertos | Out-Null }
docker run -d --name taller-argo-puertos --network kind `
    -p 127.0.0.1:30180:30180 -p 127.0.0.1:30181:30181 -p 127.0.0.1:30182:30182 `
    nginx:1.29-alpine-slim sh -c "echo '$conf' > /etc/nginx/nginx.conf && nginx -g 'daemon off;'"
