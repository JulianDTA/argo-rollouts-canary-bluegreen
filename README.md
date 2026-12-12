# Despliegue progresivo con Argo Rollouts: Canary y Blue-Green

- **Taller:** Argo Rollouts · Progreso 2 · Tarea individual
- **Autor:** JulianDTA
- **Repositorio:** https://github.com/JulianDTA/argo-rollouts-canary-bluegreen

Una aplicación web pasa de la versión v1 a la v2 sin cortar el servicio, primero con **Canary** (el tráfico sube de 20 en 20 %) y después con **Blue-Green** (las dos versiones conviven y se cambia de golpe). En ambos casos se publica luego una v3 defectuosa y se hace **rollback**.

**Resultado:** con Canary, el fallo de v3 afectó solo al 14,5 % de las peticiones (29 de 200) y desapareció con `abort`. Con Blue-Green, al llegar v3 a todos los usuarios falló el 48,5 % (97 de 200), y el rollback tardó 2,7 segundos.

---

## 1. Cumplimiento de las condiciones

| Condición | Cómo se cumple | Evidencia |
|---|---|---|
| Recurso `Rollout` en lugar de `Deployment` | `kind: Rollout` en los dos manifiestos | 5.1 |
| Canary con incrementos de 20 % | `setWeight` 20, 40, 60, 80 y 100 % final | 5.2 a 5.4 |
| Pausas entre etapas | Un `pause` después de cada incremento | 5.2 a 5.4 |
| Duración de pausa para validar a mano | `pause: { duration: 2m }` en el 40 % y el 60 % | 5.3 |
| Imágenes diferenciadas v1 y v2 | `taller-argo-rollouts:v1` (azul) y `:v2` (verde) | 4 |
| Promoción manual | `pause: {}` en el 20 % y el 80 %; `autoPromotionEnabled: false` en Blue-Green | 5.2, 6.2 |
| Rollback simulando un problema | v3 devuelve HTTP 500; se usa `abort` y `undo` | 5.5, 6.3 |

## 2. Entorno

| Elemento | Valor |
|---|---|
| Cluster | kind en Docker Desktop: 1 control-plane y 2 workers |
| Kubernetes | v1.37.0 |
| Argo Rollouts | v1.11.0 (controlador y dashboard oficiales) |
| Aplicación | nginx con una página y una API que dicen qué versión responde |

![Entorno](capturas/01-entorno.png)

Las imágenes con fondo oscuro muestran la salida literal de los comandos, guardada por [scripts/demo.ps1](scripts/demo.ps1) en [evidencias/](evidencias/) y pasada a imagen para el informe. Las de la aplicación y las del panel de Argo son capturas del navegador.

## 3. Arquitectura

![Arquitectura](capturas/00-arquitectura.svg)

| | Canary | Blue-Green |
|---|---|---|
| Cómo entra la versión nueva | Poco a poco, junto a la anterior | Completa, en un Service aparte |
| Quién la ve al principio | Una parte de los usuarios | Solo el equipo que valida |
| Pods durante el cambio | 5 (más 1 temporal) | El doble: 2 + 2 |
| Cómo se vuelve atrás | Se quitan los Pods nuevos | El Service vuelve a la versión anterior |
| Cuándo conviene | Medir el efecto con tráfico real y bajo riesgo | Cambiar de golpe, sin mezclar versiones |

### Configuración del Canary ([k8s/canary/rollout.yaml](k8s/canary/rollout.yaml))

```yaml
kind: Rollout
spec:
  replicas: 5
  strategy:
    canary:
      maxSurge: 1
      maxUnavailable: 0              # nunca hay menos de 5 Pods atendiendo
      steps:
        - setWeight: 20
        - pause: {}                  # espera siempre una promoción manual
        - setWeight: 40
        - pause: { duration: 2m }    # ventana para validar; después avanza sola
        - setWeight: 60
        - pause: { duration: 2m }
        - setWeight: 80
        - pause: {}                  # última validación manual antes del 100 %
```

Se usan **5 réplicas** porque así cada Pod recibe una quinta parte del tráfico: cambiar un Pod equivale a mover un 20 %. No hace falta Ingress ni service mesh, aunque con este método el incremento mínimo depende del número de Pods.

### Configuración del Blue-Green ([k8s/blue-green/rollout.yaml](k8s/blue-green/rollout.yaml))

```yaml
kind: Rollout
spec:
  replicas: 2
  strategy:
    blueGreen:
      activeService: app-bluegreen-active      # usuarios
      previewService: app-bluegreen-preview    # validación
      autoPromotionEnabled: false              # promoción manual
      scaleDownDelaySeconds: 600               # la versión anterior sigue encendida 10 minutos
```

## 4. Imágenes de la aplicación

Las tres salen del mismo [Dockerfile](app/Dockerfile) con distintos `build-args`:

| Imagen | Color | Comportamiento |
|---|---|---|
| `taller-argo-rollouts:v1` | Azul | Correcto |
| `taller-argo-rollouts:v2` | Verde | Correcto |
| `taller-argo-rollouts:v3` | Naranja | La mitad de las peticiones devuelve HTTP 500 |

La sonda de v3 responde bien a propósito: para Kubernetes los Pods están sanos, y el fallo solo se descubre validando el tráfico. Es el tipo de error que un `Deployment` normal dejaría llegar a todos los usuarios.

La página hace peticiones a `/api/version` y dibuja un cuadro por respuesta, con el color de la versión que contestó.

## 5. Canary

Los porcentajes medidos salen de [scripts/medir-trafico.ps1](scripts/medir-trafico.ps1), que envía 200 peticiones en cada etapa. El reparto es aleatorio, así que varía unos puntos alrededor del valor configurado.

| Etapa | Cómo se avanzó | v1 medido | v2 medido | Errores |
|---|---|---|---|---|
| Inicio | Despliegue inicial | 100 % | 0 % | 0 |
| 20 % | `set image` a v2 | 80 % | 20 % | 0 |
| 40 % | Promoción manual | 61 % | 39 % | 0 |
| 60 % | Automático tras 2 minutos | 35 % | 65 % | 0 |
| 80 % | Promoción manual anticipada | 16,5 % | 83,5 % | 0 |
| 100 % | Promoción manual | 0 % | 100 % | 0 |

### 5.1 Despliegue inicial de v1

`kubectl apply -f k8s/canary/` crea el Rollout y el Service. La consulta pide también `deployments` y no aparece ninguno: el Rollout gestiona directamente su ReplicaSet y sus 5 Pods.

![Rollout con v1](capturas/02-canary-v1.png)

![Aplicación en v1](capturas/app-canary-v1.png)

### 5.2 20 %: pausa hasta la promoción manual

Al cambiar la imagen a v2, Argo crea un Pod nuevo, retira uno antiguo y se detiene (`Paused`, `CanaryPauseStep`). Como la pausa no tiene duración, no avanza hasta que alguien promueve.

![Canary al 20 %](capturas/03-canary-20.png)

![Aplicación con 20 % de v2](capturas/app-canary-20.png)

El panel de Argo muestra todos los pasos y los botones **Promote** y **Abort**, que hacen lo mismo que los comandos:

![Panel de Argo al 20 %](capturas/panel-canary-20.png)

### 5.3 40 % y 60 %: pausa de 2 minutos

Se valida v2 y se promueve a mano con `argo.ps1 promote app-canary`. Empieza una pausa de 2 minutos para revisar la versión.

![Canary al 40 %](capturas/04-canary-40.png)

Nadie interviene, la pausa vence y el Rollout pasa solo al 60 %. Si se detecta un problema durante la ventana, se puede abortar.

![Canary al 60 %](capturas/05-canary-60.png)

![Aplicación con 60 % de v2](capturas/app-canary-60.png)

### 5.4 80 % y 100 %

La segunda pausa de 2 minutos no se agota: v2 ya está validada y se promueve antes de tiempo. En el 80 % hay otra pausa sin duración.

![Canary al 80 %](capturas/06-canary-80.png)

La última promoción lleva v2 al 100 % y la convierte en la versión estable (`stable`).

![Canary completado](capturas/07-canary-100.png)

### 5.5 Simulación del problema y rollback

Se publica v3. El Rollout se detiene en el 20 % con todos los Pods en `Healthy`, pero la medición muestra el fallo: **29 de las 44 peticiones que atendió v3 devolvieron HTTP 500**. Las 156 que atendió v2 fueron correctas.

![Fallo en v3](capturas/08-canary-fallo.png)

![Aplicación con errores de v3](capturas/app-canary-fallo.png)

El rollback tiene dos pasos:

1. **`abort`** devuelve todo el tráfico a v2. La medición siguiente da 200 respuestas correctas de 200. El Rollout queda `Degraded` porque el manifiesto todavía pide v3.
2. **`undo`** devuelve el manifiesto a v2 y el Rollout vuelve a `Healthy`, sin reiniciar ningún Pod de v2.

![Rollback del Canary](capturas/09-canary-rollback.png)

![Panel de Argo tras el abort](capturas/panel-canary-abort.png)

## 6. Blue-Green

| Momento | Usuarios (`active`) | Validación (`preview`) | Errores para los usuarios |
|---|---|---|---|
| Despliegue de v2 | 100 % v1 | 100 % v2 | 0 |
| Promoción | 100 % v2 | v2 | 0 |
| v3 promovida | 100 % v3 | v3 | 97 de 200 |
| Rollback | 100 % v2 | v2 | 0 |

### 6.1 v2 en preview

v2 arranca completa, pero los usuarios siguen en v1. Cada Service apunta a una sola versión gracias a la etiqueta `rollouts-pod-template-hash` que Argo añade a su selector.

![Blue-Green con v2 en preview](capturas/12-bluegreen-preview.png)

| Usuarios: `localhost:30181` | Validación: `localhost:30182` |
|---|---|
| ![Activo en v1](capturas/app-bluegreen-activo-v1.png) | ![Preview en v2](capturas/app-bluegreen-preview-v2.png) |

![Panel de Argo en Blue-Green](capturas/panel-bluegreen-preview.png)

### 6.2 Promoción manual

`promote` cambia el selector del Service activo y el 100 % del tráfico pasa a v2 de una vez. Los Pods de v1 quedan encendidos con una cuenta atrás (`delay`), listos para un rollback.

![Promoción a v2](capturas/13-bluegreen-promocion.png)

### 6.3 Simulación del problema y rollback

Para simular el incidente, v3 se promueve sin revisar antes el preview. El fallo alcanza a todos los usuarios:

![Fallo de v3 para todos los usuarios](capturas/14-bluegreen-fallo.png)

![Aplicación con errores](capturas/app-bluegreen-fallo.png)

Con `undo`, el Service activo vuelve a v2 en **2,7 segundos**. Es tan rápido porque los Pods de v2 seguían encendidos: solo cambia el Service.

![Rollback inmediato](capturas/15-bluegreen-rollback.png)

![Aplicación recuperada](capturas/app-bluegreen-rollback.png)

## 7. Cómo reproducirlo

Requisitos: Docker Desktop, `kubectl` y [kind](https://kind.sigs.k8s.io/). Para las capturas, también Node.js 22 o superior y Edge.

```powershell
kind create cluster --config kind-cluster.yaml
.\scripts\01-construir-imagenes.ps1
.\scripts\02-instalar-argo-rollouts.ps1
.\scripts\demo.ps1
```

Para hacerlo a mano:

```powershell
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/canary/
.\scripts\argo.ps1 set image app-canary app=taller-argo-rollouts:v2    # nueva versión
.\scripts\argo.ps1 get rollout app-canary                              # ver el estado
.\scripts\argo.ps1 promote app-canary                                  # promoción manual
.\scripts\argo.ps1 abort app-canary                                    # parar y volver a la estable
.\scripts\argo.ps1 undo app-canary                                     # rollback del manifiesto
```

[scripts/argo.ps1](scripts/argo.ps1) ejecuta el CLI oficial dentro del Pod del dashboard. Con el plugin instalado en el equipo, el comando equivalente es `kubectl argo rollouts promote app-canary -n taller-argo`.

Panel web: `kubectl -n argo-rollouts port-forward svc/argo-rollouts-dashboard 3100:3100` y abrir http://localhost:3100/rollouts.

| Carpeta | Contenido |
|---|---|
| `app/` | Dockerfile, configuración de nginx y página |
| `k8s/` | Namespace, Rollouts y Services |
| `scripts/` | Preparación, demostración, medición de tráfico y capturas |
| `evidencias/` | Salida de texto de cada paso |
| `capturas/` | Imágenes del informe |

## 8. Incidencias

- **Plugin de kubectl bloqueado.** El control de aplicaciones de Windows no permitió ejecutar `kubectl-argo-rollouts.exe`. Se usó el mismo CLI desde la imagen oficial del dashboard, dentro del cluster.
- **Controlador que se reiniciaba.** Con poca memoria, el API server tardaba más de 10 segundos en algunos picos y el controlador perdía su turno de líder (*lease*). Con una sola réplica esa elección no aporta nada, así que se desactivó con `--leader-elect=false`. Después se repitió la demostración completa sin ningún reinicio; las evidencias son de esa ejecución.
- **`port-forward` no sirve para medir un Canary.** Conecta siempre con el mismo Pod y no muestra el reparto. Por eso los Services son `NodePort` y nginx cierra la conexión tras cada petición.

## 9. Conclusiones

- Un `Rollout` añade al `Deployment` lo que le falta para publicar con control: pasos, pausas, promoción manual y vuelta atrás.
- **Canary limita el daño.** El mismo fallo afectó al 14,5 % de las peticiones con Canary y al 48,5 % con Blue-Green ya promovido.
- **Blue-Green vuelve atrás muy rápido**, a cambio de mantener el doble de Pods durante el cambio. Su protección es revisar el preview: si se promueve sin mirar, el fallo llega a todos.
- **Que los Pods estén sanos no significa que la versión funcione.** v3 pasaba todas las sondas. Las pausas solo sirven si en ellas se mide algo.
- En producción, el siguiente paso sería automatizar la validación con un `AnalysisTemplate` que consulte métricas (por ejemplo, de Prometheus) y aborte sin intervención.
