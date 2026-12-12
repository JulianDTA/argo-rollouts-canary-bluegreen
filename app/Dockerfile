# Un solo Dockerfile y tres imágenes: la versión, el color y el fallo
# simulado se fijan con build-args (ver scripts/01-construir-imagenes.ps1).
FROM nginx:1.29-alpine-slim

ARG VERSION=v1
ARG COLOR=#2563eb
# Porcentaje de peticiones a /api/version que devuelven HTTP 500 (vacío = ninguna)
ARG FALLO=""

COPY default.conf /etc/nginx/conf.d/default.conf
COPY index.html   /usr/share/nginx/html/index.html

RUN sed -i "s/__VERSION__/${VERSION}/g; s/__COLOR__/${COLOR}/g" \
        /etc/nginx/conf.d/default.conf /usr/share/nginx/html/index.html \
 && if [ -n "$FALLO" ]; then \
        sed -i "s/# __FALLO__/${FALLO}% error;/" /etc/nginx/conf.d/default.conf; \
    fi \
 && nginx -t

LABEL org.opencontainers.image.version="${VERSION}"
EXPOSE 80
