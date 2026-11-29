#!/usr/bin/env bash
# Crea o actualiza los servicios AWS con CloudFormation (infraestructura como codigo)
# y sube el codigo de la Lambda. Lo ejecuta el pipeline (o tu, a mano) en el nodo manager.
# Las credenciales vienen del rol de la instancia EC2 (LabInstanceProfile): no hay claves en el repo.
# Uso (en el manager, desde la raiz del repositorio):  bash aws/provisionar.sh
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
STACK="tienda-aws"

# IP publica de este nodo manager: API Gateway y la Lambda la usan para llegar a Swarm.
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
IP_PUBLICA=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4)
echo "IP publica del manager: $IP_PUBLICA"

echo "==> 1. CloudFormation: cola SQS, cola de errores, Lambda y API Gateway"
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "$STACK" \
  --template-file aws/plantilla.yml \
  --parameter-overrides BackendHost="$IP_PUBLICA" \
  --no-fail-on-empty-changeset

salida() {
  aws cloudformation describe-stacks --region "$REGION" --stack-name "$STACK" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}

echo "==> 2. Subiendo el codigo de la Lambda (lambda/notificar_pedido.py)"
rm -f lambda.zip
(cd lambda && python3 -m zipfile -c ../lambda.zip notificar_pedido.py)
aws lambda update-function-code --region "$REGION" \
  --function-name "$(salida LambdaNombre)" \
  --zip-file fileb://lambda.zip >/dev/null
aws lambda wait function-updated --region "$REGION" --function-name "$(salida LambdaNombre)"
rm -f lambda.zip

echo "==> 3. Recursos creados"
aws cloudformation describe-stacks --region "$REGION" --stack-name "$STACK" \
  --query "Stacks[0].Outputs" --output table
