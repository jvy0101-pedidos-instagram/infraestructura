#!/usr/bin/env bash
# Convierte esta instancia en el nodo MANAGER del cluster y crea el registro de imagenes.
# Se ejecuta UNA vez, solo en el manager:  bash swarm/scripts/01-iniciar-manager.sh
set -euo pipefail

# IP privada de la instancia (la usan los workers para unirse), leida desde la metadata de EC2.
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
IP_PRIVADA=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)

if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != "active" ]; then
  docker swarm init --advertise-addr "$IP_PRIVADA"
else
  echo "Este nodo ya pertenece a un Swarm."
fi

# Registro privado de imagenes como servicio del cluster. Se publica en el puerto 5000 de TODOS
# los nodos (routing mesh), por eso los workers descargan las imagenes desde 127.0.0.1:5000.
if ! docker service inspect registry >/dev/null 2>&1; then
  docker service create --name registry \
    --publish published=5000,target=5000 \
    --constraint node.role==manager \
    --mount type=volume,source=registry-data,target=/var/lib/registry \
    registry:2
fi

echo
echo "=== Comando para unir un WORKER (copialo y ejecutalo en cada worker) ==="
docker swarm join-token worker
echo
echo "=== Comando para unir otro MANAGER (opcional, para alta disponibilidad) ==="
docker swarm join-token manager
