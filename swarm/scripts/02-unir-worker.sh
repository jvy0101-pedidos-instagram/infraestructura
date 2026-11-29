#!/usr/bin/env bash
# Une esta instancia al cluster como WORKER.
# Uso (en el worker):  bash 02-unir-worker.sh <TOKEN> <IP_PRIVADA_DEL_MANAGER>
# El TOKEN y la IP los muestra 01-iniciar-manager.sh (o "docker swarm join-token worker" en el manager).
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "Uso: $0 <TOKEN> <IP_PRIVADA_DEL_MANAGER>"
  exit 1
fi

docker swarm join --token "$1" "$2:2377"
echo "Listo. En el manager, 'docker node ls' debe mostrar este nodo como Ready."
