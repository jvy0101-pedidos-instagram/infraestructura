#!/usr/bin/env bash
# Despliega (o actualiza) el stack "tienda" en el cluster.
# Lee la URL de la cola SQS desde la plataforma AWS (stack de CloudFormation "tienda-aws"),
# para que Pedidos publique sus eventos ahi.
# Uso (en el manager, desde la raiz del repositorio):  bash swarm/scripts/04-desplegar.sh
set -euo pipefail

export AWS_REGION="${AWS_REGION:-us-east-1}"
export MYSQL_ROOT_PASSWORD="${MYSQL_ROOT_PASSWORD:-duoc2026}"
export SQS_QUEUE_URL="$(aws cloudformation describe-stacks --region "$AWS_REGION" --stack-name tienda-aws \
  --query "Stacks[0].Outputs[?OutputKey=='ColaUrl'].OutputValue" --output text 2>/dev/null || true)"
if [ "$SQS_QUEUE_URL" = "None" ]; then SQS_QUEUE_URL=""; fi
echo "Cola SQS: ${SQS_QUEUE_URL:-(sin cola: Pedidos no publicara eventos)}"

docker stack deploy -c swarm/docker-stack.yml tienda
docker stack services tienda
