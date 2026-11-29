#!/usr/bin/env bash
# Clona (o actualiza) los 7 microservicios, construye sus imagenes y las sube al registro del cluster.
# Se usa para el PRIMER despliegue; despues cada repositorio actualiza su imagen con su pipeline.
# Uso (en el manager):  bash swarm/scripts/03-construir-imagenes.sh
set -euo pipefail

ORG="https://github.com/jvy0101-pedidos-instagram"
CARPETA="$HOME/servicios"
SERVICIOS="catalogo clientes pedidos pagos despachos notificaciones autenticacion"

mkdir -p "$CARPETA"
for s in $SERVICIOS; do
  echo "==> $s"
  if [ -d "$CARPETA/$s/.git" ]; then
    git -C "$CARPETA/$s" pull --ff-only
  else
    git clone "$ORG/$s.git" "$CARPETA/$s"
  fi
  docker build -t "127.0.0.1:5000/$s:latest" "$CARPETA/$s"
  docker push "127.0.0.1:5000/$s:latest"
done

echo "Imagenes en el registro:"
curl -s http://127.0.0.1:5000/v2/_catalog
echo
