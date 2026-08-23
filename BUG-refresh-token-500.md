## Resumen

En gbrain 0.46.2.0, el endpoint `POST /token` con `grant_type=refresh_token` devuelve **500 Internal Server Error** para cualquier `client_id` que exista en `oauth_clients`, sin importar si el refresh token es válido, inválido o inventado. La renovación de tokens no funciona para ningún cliente.

## Impacto

Como el servidor corre con `--token-ttl` (en nuestro caso 30 días), todo cliente MCP pierde el acceso al cumplirse el TTL y **no puede recuperarlo solo**: Claude Code interpreta el 500 como fallo transitorio y no dispara el flujo de re-autorización, que sí dispararía con un `400 invalid_grant`. El resultado es una caída silenciosa.

En nuestro despliegue esto dejó a 20 agentes sin acceso al brain durante ~45 horas y nadie se enteró hasta que uno de ellos necesitó consultar. En la base quedó únicamente la fila del access token vencido del cliente afectado; la fila del refresh token no existe.

## Reproducción

Con el servidor corriendo (`gbrain serve --http --enable-dcr --bind 0.0.0.0 --token-ttl 2592000`):

```bash
# 1. client_id INEXISTENTE + refresh inventado → 400 (correcto)
curl -s -o /dev/null -w "%{http_code}\n" -X POST http://localhost/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode grant_type=refresh_token \
  --data-urlencode refresh_token=inventado \
  --data-urlencode client_id=gbrain_cl_noexiste

# 2. client_id REGISTRADO + refresh inventado → 500
curl -s -o /dev/null -w "%{http_code}\n" -X POST http://localhost/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode grant_type=refresh_token \
  --data-urlencode refresh_token=inventado \
  --data-urlencode client_id=<un client_id real de oauth_clients>

# 3. client_id REGISTRADO con tokens vigentes + refresh inventado → 500
```

Lo revelador es el contraste entre los casos 1 y 2: el caso que debería fallar peor (cliente inexistente) es el único que responde bien. El crash ocurre después de resolver el cliente y antes de validar el refresh token — un refresh token real y vigente da el mismo 500.

No aparece traceback en `docker logs`; el 500 sale sin registro.

## Comportamiento esperado

- Refresh token válido y vigente → `200` con tokens nuevos.
- Refresh token desconocido, vencido o de otro cliente → `400 invalid_grant`, que es lo que permite al cliente re-autorizarse solo.
- Nunca un `500` en un camino de validación de credenciales.

## Observación secundaria

`--token-ttl` aplica el mismo valor al access token y al refresh token. Sería preferible que el refresh viva bastante más que el access; si ambos vencen juntos, la ventana de recuperación es cero incluso con el refresh funcionando.

También notamos acumulación de registros huérfanos: 24 de 36 filas de `oauth_clients` no tienen ningún token asociado.

## Entorno

- gbrain 0.46.2.0 (binario Bun), imagen construida 2026-07-19
- Postgres 17 embebido en el mismo contenedor
- Flags: `serve --http --enable-dcr --bind 0.0.0.0 --token-ttl 2592000`
- Clientes: Claude Code (MCP HTTP) vía DCR
