#!/usr/bin/env bash
# Cambia la cantidad de replicas de un servicio y muestra en que nodo quedo cada una.
# Uso:  bash swarm/scripts/05-escalar.sh pedidos 4
set -euo pipefail

SERVICIO="${1:?Indica el servicio, por ejemplo: pedidos}"
REPLICAS="${2:?Indica la cantidad de replicas, por ejemplo: 4}"

docker service scale "tienda_${SERVICIO}=${REPLICAS}"
docker service ps "tienda_${SERVICIO}" --filter desired-state=running \
  --format "table {{.Name}}\t{{.Node}}\t{{.CurrentState}}"
