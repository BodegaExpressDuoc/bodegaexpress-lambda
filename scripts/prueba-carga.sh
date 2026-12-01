#!/bin/bash
# Prueba de carga del escalado de la Lambda de alerta de stock.
# Envía N eventos de artículos a la cola SQS y muestra cada 5 s cuántos mensajes
# quedan por procesar, hasta que la cola se vacía.
#
# Uso: bash scripts/prueba-carga.sh [cantidad]
#   Carga baja: bash scripts/prueba-carga.sh 10
#   Carga alta: bash scripts/prueba-carga.sh 200
# Requiere credenciales de AWS (Learner Lab) en la terminal. Opcional: AWS_REGION.
# Monitoreo: CloudWatch > Métricas > Lambda > bodegaexpress-alerta-stock
#            (ConcurrentExecutions, Invocations, Duration).
set -euo pipefail

CANTIDAD="${1:-10}"
REGION="${AWS_REGION:-us-east-1}"
COLA="bodegaexpress-eventos-articulos"

[[ "$CANTIDAD" =~ ^[1-9][0-9]*$ ]] || { echo "La cantidad debe ser un número mayor que 0"; exit 1; }

COLA_URL=$(aws sqs get-queue-url --region "$REGION" --queue-name "$COLA" --query QueueUrl --output text)
FECHA=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo "== Enviando $CANTIDAD mensajes a $COLA ($FECHA)"
# SQS acepta hasta 10 mensajes por envío; el stock va de 0 a 9 (los menores que 5 generan alerta).
for ((inicio = 1; inicio <= CANTIDAD; inicio += 10)); do
  entradas=""
  for ((i = inicio; i < inicio + 10 && i <= CANTIDAD; i++)); do
    cuerpo="{\\\"operacion\\\":\\\"ACTUALIZACION\\\",\\\"articuloId\\\":$i,\\\"nombre\\\":\\\"Prueba carga $i\\\",\\\"stock\\\":$((i % 10)),\\\"fecha\\\":\\\"$FECHA\\\"}"
    entradas+="{\"Id\":\"m$i\",\"MessageBody\":\"$cuerpo\"},"
  done
  aws sqs send-message-batch --region "$REGION" --queue-url "$COLA_URL" \
    --entries "[${entradas%,}]" --query 'length(Successful)' --output text > /dev/null
done
echo "Enviados: $CANTIDAD"

echo "== Monitoreo de la cola (visibles = esperando, en vuelo = procesándose)"
while true; do
  read -r VISIBLES EN_VUELO < <(aws sqs get-queue-attributes --region "$REGION" --queue-url "$COLA_URL" \
    --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible \
    --query 'Attributes.[ApproximateNumberOfMessages, ApproximateNumberOfMessagesNotVisible]' --output text)
  echo "$(date +%H:%M:%S)  visibles=$VISIBLES  en_vuelo=$EN_VUELO"
  [ "$VISIBLES" = "0" ] && [ "$EN_VUELO" = "0" ] && break
  sleep 5
done
echo "== Cola vacía. Revisa ConcurrentExecutions e Invocations en CloudWatch (pueden tardar 1-2 min en aparecer)."
