"""
AWS Lambda: notificar_pedido

Se ejecuta sola cada vez que llega un mensaje a la cola SQS "tienda-pedidos".
El microservicio Pedidos publica ahi el evento PEDIDO_CREADO cuando una clienta compra.

Requerimiento funcional que cubre: avisar a la clienta que su pedido fue recibido.
La Lambda registra esa notificacion en el microservicio Notificaciones (POST /api/v1/notificaciones),
que la guarda en su base de datos.

Si Notificaciones falla, la Lambda lanza un error: SQS vuelve a entregar el mensaje y,
despues de 3 intentos, lo mueve a la cola de errores "tienda-pedidos-dlq".
Todo lo que imprime queda en CloudWatch Logs (/aws/lambda/tienda-notificar-pedido).
"""
import json
import os
import urllib.request

# URL del microservicio Notificaciones; la define la plantilla CloudFormation.
NOTIFICACIONES_URL = os.environ["NOTIFICACIONES_URL"]


def handler(event, context):
    procesados = 0
    for record in event.get("Records", []):
        evento = json.loads(record["body"])
        print(json.dumps({
            "paso": "mensaje recibido",
            "messageId": record["messageId"],
            "evento": evento.get("evento"),
            "pedidoId": evento.get("pedidoId"),
        }))

        if evento.get("evento") != "PEDIDO_CREADO":
            print("Evento ignorado: no es PEDIDO_CREADO")
            continue

        notificacion = {
            "clienteId": evento["clienteId"],
            "canal": "WHATSAPP",
            "mensaje": "Recibimos tu pedido #{} por ${}. Te avisaremos cuando sea despachado.".format(
                evento["pedidoId"], evento["total"]
            ),
        }
        respuesta = registrar_notificacion(notificacion)
        print(json.dumps({"paso": "notificacion registrada", "pedidoId": evento["pedidoId"], "respuesta": respuesta}))
        procesados += 1

    return {"procesados": procesados}


def registrar_notificacion(notificacion):
    peticion = urllib.request.Request(
        NOTIFICACIONES_URL + "/api/v1/notificaciones",
        data=json.dumps(notificacion).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(peticion, timeout=10) as r:
        return json.loads(r.read().decode("utf-8"))
