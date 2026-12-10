# Infraestructura – Sistema de pedidos para vendedores de Instagram

Este repositorio despliega los 7 microservicios del sistema en un clúster **Docker Swarm** sobre AWS EC2. También crea con **CloudFormation** los servicios AWS que los conectan: una cola **SQS**, una función **Lambda** y **API Gateway**. Cada microservicio vive en su propio repositorio de la organización [jvy0101-pedidos-instagram](https://github.com/jvy0101-pedidos-instagram).

## Diagrama de arquitectura

![Arquitectura del sistema](docs/arquitectura.png)

Archivo editable: [docs/diagrama-editable.drawio](docs/diagrama-editable.drawio), se abre con draw.io.

## Flujo completo de una compra

```
Cliente (Postman)
   │  POST /api/v1/pedidos
   ▼
API Gateway (HTTP API, con límite de peticiones)
   │
   ▼
Docker Swarm en EC2 ── pedidos (2 réplicas)
   │   ├─ consulta a clientes y catalogo (red interna de Swarm)
   │   ├─ guarda el pedido en MySQL (pedidos_db)
   │   └─ publica PEDIDO_CREADO en SQS y responde 201 sin esperar
   ▼
Amazon SQS (tienda-pedidos)  ── 3 fallos ──▶ tienda-pedidos-dlq
   │
   ▼
AWS Lambda (tienda-notificar-pedido)
   │  POST /api/v1/notificaciones
   ▼
notificaciones guarda el aviso al cliente   +   logs en CloudWatch
```

Después, pagos marca el pedido como `PAGADO` y despachos lo lleva a `DESPACHADO` y `ENTREGADO`.

## Estructura

```
docker-compose.yml          Levanta todo en tu PC (desarrollo local)
swarm/docker-stack.yml      Stack del clúster: réplicas, rolling update, red overlay, límites de memoria
swarm/scripts/
  00-instalar-docker.sh     Instala Docker y Git en cada EC2 (Amazon Linux 2023)
  01-iniciar-manager.sh     docker swarm init + registro privado de imágenes
  02-unir-worker.sh         Une un worker al clúster
  03-construir-imagenes.sh  Construye las 7 imágenes y las sube al registro
  04-desplegar.sh           docker stack deploy del stack "tienda"
  05-escalar.sh             Cambia las réplicas de un servicio
aws/plantilla.yml           CloudFormation: SQS + DLQ, Lambda, disparador, API Gateway
aws/provisionar.sh          Aplica la plantilla y sube el código de la Lambda
lambda/notificar_pedido.py  Código de la Lambda (Python 3.13)
.github/workflows/          Pipeline: validar → provisionar AWS → desplegar en Swarm
```

## Puertos

| Servicio | Puerto publicado | Ruta |
| --- | --- | --- |
| catalogo | 8081 | /api/v1/productos |
| clientes | 8082 | /api/v1/clientes |
| pedidos | 8083 | /api/v1/pedidos |
| pagos | 8084 | /api/v1/pagos |
| despachos | 8085 | /api/v1/despachos |
| notificaciones | 8086 | /api/v1/notificaciones |
| autenticacion | 8087 | /api/v1/auth, /api/v1/usuarios |

Dentro del contenedor todos escuchan en 8080. Entre ellos se llaman por nombre, por ejemplo `http://clientes:8080`.

## 1. Ejecutar en tu PC (Docker Compose)

Clona los 7 repositorios y este, todos en la misma carpeta:

```bash
for s in catalogo clientes pedidos pagos despachos notificaciones autenticacion infraestructura; do
  git clone https://github.com/jvy0101-pedidos-instagram/$s.git
done
cd infraestructura
docker compose up -d --build
docker compose ps
```

La primera vez compila los 7 servicios dentro de Docker y tarda varios minutos. MySQL queda en el puerto 3307 de tu PC para no chocar con otro MySQL. Para apagar todo: `docker compose down` (con `-v` también borra los datos).

## 2. Preparar AWS (AWS Academy, región us-east-1)

1. **Grupo de seguridad** `swarm-sg` con estas reglas de entrada:
   - 22/TCP desde tu IP (SSH o EC2 Instance Connect).
   - 8081–8087/TCP desde `0.0.0.0/0` (API Gateway llega por internet).
   - 2377/TCP, 7946/TCP, 7946/UDP y 4789/UDP con origen el **mismo grupo** `swarm-sg` (tráfico interno de Swarm).
2. **Dos instancias EC2** con Amazon Linux 2023, el grupo `swarm-sg` y el perfil **LabInstanceProfile**, que entrega las credenciales de AWS sin escribir claves:
   - `swarm-manager`: t3.large, 30 GiB de disco.
   - `swarm-worker-1`: t3.medium, 20 GiB de disco.
3. En **cada** instancia, clona este repositorio e instala Docker:

```bash
sudo dnf install -y git
git clone https://github.com/jvy0101-pedidos-instagram/infraestructura.git
cd infraestructura
bash swarm/scripts/00-instalar-docker.sh
exit   # vuelve a entrar para usar docker sin sudo
```

## 3. Crear el clúster Swarm

En el **manager**:

```bash
cd infraestructura
bash swarm/scripts/01-iniciar-manager.sh
```

El script imprime el comando `docker swarm join --token ...`. En el **worker**:

```bash
bash infraestructura/swarm/scripts/02-unir-worker.sh <TOKEN> <IP_PRIVADA_DEL_MANAGER>
```

De vuelta en el manager, `docker node ls` debe mostrar los dos nodos como `Ready`.

### Agregar más nodos

- **Otro worker:** crea una EC2 igual, ejecuta `00-instalar-docker.sh` y luego `02-unir-worker.sh` con el token que muestra `docker swarm join-token worker` en el manager.
- **Otro manager:** en el manager actual ejecuta `docker swarm join-token manager` y corre ese comando en la nueva instancia. Para tolerar la caída de un manager se usan 3 managers (Swarm necesita mayoría).
- **Sacar un nodo:** `docker node update --availability drain <nodo>` mueve sus réplicas a otros nodos. Después, en ese nodo, `docker swarm leave`.

## 4. Primer despliegue

En el manager, desde `infraestructura`:

```bash
bash swarm/scripts/03-construir-imagenes.sh   # construye y sube las 7 imágenes
bash aws/provisionar.sh                       # crea SQS, Lambda y API Gateway con CloudFormation
bash swarm/scripts/04-desplegar.sh            # despliega el stack "tienda"
docker stack services tienda
```

`provisionar.sh` termina mostrando la URL de API Gateway (`ApiUrl`) y la de la cola (`ColaUrl`).

## 5. CI/CD con GitHub Actions

Cada microservicio tiene `.github/workflows/ci-cd.yml`:

- **En push o pull request a `develop` y `main`:** compila, ejecuta las pruebas (`./mvnw verify`) y guarda el JAR como artefacto, en un runner de GitHub.
- **En push a `main`:** además construye la imagen, la sube al registro del clúster y hace `docker service update` (rolling update, una réplica a la vez y sin cortar el servicio).

Este repositorio tiene `infraestructura.yml`: valida la plantilla, la Lambda y el stack, y en `main` ejecuta `provisionar.sh` y `04-desplegar.sh`.

Las ramas se usan así: `feature/*` → pull request a `develop` (solo CI) → pull request a `main` (CI + despliegue).

### Runner en el manager (una vez)

1. En GitHub: organización → **Settings → Actions → Runners → New runner → Linux**. Copia los comandos que muestra y ejecútalos en el manager.
2. En **Settings → Actions → Runner groups → Default**, activa **Allow public repositories**, porque los repositorios son públicos.
3. Déjalo corriendo como servicio: `sudo ./svc.sh install ec2-user && sudo ./svc.sh start`.

## 6. Probar el flujo completo

Usa la URL de API Gateway (`ApiUrl`):

```bash
API=https://xxxxxxxx.execute-api.us-east-1.amazonaws.com

curl -s -X POST $API/api/v1/clientes -H "Content-Type: application/json" \
  -d '{"nombre":"Camila Rojas","usuarioInstagram":"@camila.ep3","telefono":"+56911112222","email":"camila@correo.cl","direccion":"Av. Siempre Viva 123"}'

curl -s -X POST $API/api/v1/productos -H "Content-Type: application/json" \
  -d '{"sku":"POL-001","nombre":"Polera negra","descripcion":"Algodon","talla":"M","color":"Negro","precio":12990,"stock":5,"activo":true}'

curl -s -X POST $API/api/v1/pedidos -H "Content-Type: application/json" \
  -d '{"clienteId":1,"items":[{"productoId":1,"cantidad":2}]}'

# Unos segundos después, la Lambda ya registró el aviso:
curl -s $API/api/v1/notificaciones
```

Para seguir el recorrido:

- **Pedidos publicó en SQS:** `docker service logs tienda_pedidos | grep PEDIDO_CREADO`.
- **La Lambda lo procesó:** consola de AWS → CloudWatch → Log groups → `/aws/lambda/tienda-notificar-pedido`.
- **Mensajes fallidos:** consola de SQS → `tienda-pedidos-dlq`.

## 7. Escalar réplicas

```bash
bash swarm/scripts/05-escalar.sh pedidos 4
docker service ps tienda_pedidos
```

Swarm reparte las réplicas entre los nodos y balancea las peticiones entre ellas (routing mesh). El escalado es manual: lo automático es el reparto y el reemplazo de una réplica que se cae.

## Seguridad aplicada

- API Gateway es la entrada pública, con límite de 10 peticiones por segundo y ráfaga de 20.
- `/api/v1/usuarios` exige un token JWT emitido por autenticacion (`/api/v1/auth/login`).
- Las imágenes corren con un usuario sin privilegios, no con root.
- Ninguna credencial de AWS está en el código: se usa el rol de la instancia (LabInstanceProfile) y el de la Lambda (LabRole).
- La cola SQS cifra los mensajes en reposo (SSE-SQS).

## Problemas comunes

| Síntoma | Solución |
| --- | --- |
| Una réplica queda reiniciándose al principio | MySQL aún no estaba listo. Swarm reintenta solo; revisa con `docker service ps tienda_<servicio>`. |
| `docker node ls` no muestra el worker | Revisa las reglas 2377, 7946 y 4789 del grupo de seguridad. |
| Pedidos registra `No se pudo publicar ... en SQS` | Las instancias necesitan el perfil LabInstanceProfile. Si sigue fallando, sube a 2 el "hop limit" de metadata: `aws ec2 modify-instance-metadata-options --instance-id <id> --http-put-response-hop-limit 2 --http-endpoint enabled`. |
| `AccessDenied` en CloudFormation | Inicia el laboratorio de AWS Academy de nuevo: sus credenciales vencen cada cierta cantidad de horas. |
| API Gateway responde 503 o 504 | El servicio no está corriendo en ese puerto o el grupo de seguridad no abre 8081–8087. |
