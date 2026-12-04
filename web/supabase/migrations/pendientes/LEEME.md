# Migraciones pendientes — Befine Store

Estas migraciones **ya están escritas** pero **no aplicadas**. Cuando se cumpla su requisito, se mueven a `../` (carpeta `migrations/`) y se aplican en Supabase como migración. Cada una tiene su archivo de reversa.

Estado al 20-nov-2026: **todas las migraciones escritas están aplicadas en producción** (orden de aplicación: 01, 01b, 04, 03, 05, 06, 07, 08, 02, 09, 10, 11, 14, 15, 16 y 17). Esta carpeta queda vacía de migraciones. Números reservados: **12** (tareas programadas con pg_cron) y **13** (formulario de contacto).

## 24 · La caja suma las ventas de la página web — `../20261204_24_caja_ventas_web.sql` (escrita el 4-dic-2026; prueba en seco T01..T06 OK en Postgres local)

Pedido del dueño: la caja solo mostraba los pedidos web entregados por un chofer. Ahora suma las ventas completas: anotadas a mano (efectivo, tarjeta, transferencia) + pedidos web **pagados** (el día del pago, estén o no entregados; sin pendientes ni cancelados) + pedidos agendados entregados. La web aparece como tarjeta "Página web" y como fila "Página web (Mercado Pago)"; no se suma al filtrar por chofer. Solo cambia `caja_resumen()` y agrega `_ventas_web_rango()` (interna). Regresión: pruebas en seco 22 y 23 siguen OK. **Orden:** (1) prueba en seco, (2) aplicar 24, (3) publicar el panel. Reversa `../20261204_24_caja_ventas_web_reversa.sql` (probada).

---

## 23 · Ventas del chofer y caja — `../20261127_23_ventas_reparto.sql` (escrita el 27-nov-2026; prueba en seco T01..T15 OK en Postgres local)

Requerimiento del dueño: el formulario "Pedido fuera de la página" era lento para el chofer. Ahora el chofer **anota cada venta** en la sección Ventas (o desde Reparto): productos con + y −, cómo pagó (efectivo, transferencia o tarjeta), celular +56 9 (opcional; si el cliente ya compró se completan su dirección, trato y nombre) y dirección. Registro aparte: no crea pedido ni boleta ni entra a la ruta, pero **descuenta stock**. Al guardar se cierra solo y el chofer sigue trabajando: **no se envía nada al cliente**. El chofer ve lo vendido y el efectivo a rendir del día y anula solo sus ventas de hoy (el stock vuelve); el admin anula cualquiera. Permiso nuevo `caja.ver` (admin): **caja** del día, la semana, el mes o un rango, de todo el equipo o de un chofer = ventas anotadas + pedidos entregados (web y fuera de la página), por medio de pago, por chofer y por día, con descarga CSV. El formulario completo queda para el admin como "Pedido agendado". También cambia el texto de los avisos "En camino" y "Entregado" a tono cordial de "usted": la prueba en seco **10** (que verificaba el texto antiguo "Hola, …") queda obsoleta en sus T01/T02; el resto de las pruebas en seco da lo mismo con y sin la 23. **Orden:** (1) prueba en seco, (2) aplicar 23, (3) publicar el panel. Prueba en seco `../20261127_23_prueba_en_seco.sql` (T01..T15). Reversa `../20261127_23_ventas_reparto_reversa.sql` (probada; se detiene si hay ventas anotadas sin anular).

---

## 22 · Correcciones de la auditoría de seguridad — `../20261125_22_seguridad_auditoria.sql` (escrita el 25-nov-2026; prueba en seco T01..T14 y T10b OK en Postgres local)

Auditoría de Carlos e Iván (25-nov-2026). **#2** el uso de un cupón se cuenta al **pagar** (`confirmar_pago`), ya no al crear el pedido; el tope suma además los pedidos sin pagar del mismo cliente y un premio del Club ya puesto en un pedido sin pagar cuenta como usado; corrige el contador de los pendientes de hoy. **#3** máximo 5 pedidos sin pagar en 24 h por cuenta o invitado; `vencer_pedidos_pendientes(48)` cancela los pedidos sin pago de más de 48 h (pg_cron cada hora, job `befine-vencer-pendientes`; no se puede llamar desde la API) y, si después llega el pago, `confirmar_pago` reabre y confirma el pedido. **#5** un empleado no puede cambiarse su propio nivel de precio, estado ni marca de empresa (trigger y `editar_cliente`). **#7** el repartidor ya no lista la tabla `direcciones`: recibe solo las de su ruta por `reparto_del_dia()`. **#8** se mantiene `revisar_cupon` para visitantes (la tienda la usa antes de crear la sesión de invitado). Regresión: las pruebas en seco 02, 06–11 y 14–21 dan lo mismo con y sin la 22. **Orden:** (1) prueba en seco, (2) aplicar 22, (3) desplegar `mp-webhook` (#1: firma obligatoria si existe `MP_WEBHOOK_SECRET`), (4) publicar el sitio (escape de textos y cabeceras CSP/HSTS). Prueba en seco `../20261125_22_prueba_en_seco.sql`. Reversa `../20261125_22_seguridad_auditoria_reversa.sql` (probada: deja las funciones idénticas a la 21).

---

## 21 · Pedidos fuera de la página (WhatsApp, llamada, presencial) — `../20261125_21_pedidos_fuera_pagina.sql` (escrita el 25-nov-2026; prueba en seco T01..T15 OK en Postgres local)

Requerimiento del dueño: el chofer (o el admin) registra en Reparto los pedidos que llegan por WhatsApp, llamada o presencial, con productos del catálogo (precio vigente y despacho por comuna los pone el servidor), descuento con motivo, cobro en efectivo, tarjeta o transferencia (ya pagado o por cobrar al entregar) y boleta o factura. Nacen "En preparación" en la ruta del día elegido, descuentan stock, cuentan en Ventas del mes y en Boletas por subir, y NO suman puntos del Club (sin perfil). Permiso nuevo `pedidos.registrar` (chofer y admin); `cobrar_pedido()` registra el cobro; solo el admin corrige el descuento (`ajustar_pedido_manual()`, auditado) o anula. `reparto_del_dia()` y el aviso de WhatsApp muestran canal, total y "Total a pagar" si falta cobrar. Regresión: pruebas en seco 02, 09, 17, 18, 19 y 20 siguen OK con la 21 aplicada. **Aplicar ANTES de publicar** el panel nuevo. Prueba en seco `../20261125_21_prueba_en_seco.sql` (T01..T15). Reversa `../20261125_21_pedidos_fuera_pagina_reversa.sql` (se detiene si ya hay pedidos fuera de la página).

---

## 20 · La boleta o factura llega por correo al subirla — `../20261122_20_correo_documento.sql` (escrita el 22-nov-2026; prueba en seco T01..T08 OK en Postgres local)

Decisión del dueño: al subir el PDF en el panel, el cliente lo recibe **adjunto** en su correo (con o sin cuenta). Columnas `correo_enviado_at`, `correo_destino`, `correo_id` y `correo_error` en `documentos_tributarios`; la Edge Function `enviar-correo` con `{ tipo: "documento" }` (solo con `documentos.gestionar`) reserva el envío con un UPDATE condicional (sin duplicados), adjunta el PDF del bucket privado y, si Resend falla, lo deja pendiente con el motivo para reintentar desde el panel. Si el documento se reemplaza por otro folio, el trigger `trg_dte_reiniciar_correo` deja el envío pendiente y guarda el anterior en `raw_response->'correo_anterior'`. **Orden:** (1) aplicar 20, (2) desplegar `enviar-correo` (index.ts + plantilla.ts), (3) publicar el panel. Prueba en seco `../20261122_20_prueba_en_seco.sql` (T01..T08). Reversa `../20261122_20_correo_documento_reversa.sql`.

---

## 19 · Boletas y facturas en la tienda (opción A) — `../20261122_19_documentos_tributarios.sql` (escrita el 22-nov-2026; prueba en seco T01..T12 OK en Postgres local) — aplicada el 22-nov-2026

Decisión del dueño: los documentos se siguen emitiendo en Haulmer y la tienda guarda el PDF y el folio de cada pedido. Bucket **privado** `documentos` (solo PDF, 3 MB; sube el equipo con `documentos.gestionar`, lee el dueño del pedido con enlace temporal), columnas `archivo` y `registrado_por` en `documentos_tributarios`, un documento emitido por pedido y `registrar_documento(pedido, tipo, folio)` (pedido pagado, tipo pedido por el cliente, folio no repetido, PDF ya subido; neto = total/1,19 como Haulmer; reemplazo auditado). Deja lista la tabla para la emisión automática propia (opción B). **Aplicar ANTES de publicar** el panel con "Subir documento". Prueba en seco `../20261122_19_prueba_en_seco.sql` (T01..T12). Reversa `../20261122_19_documentos_tributarios_reversa.sql`.

---

## 18 · Trae un amigo a prueba de abusos — `../20261121_18_referidos_seguros.sql` (escrita el 21-nov-2026; prueba en seco T01..T09 OK en Postgres local)

Decisión del dueño: los 10 puntos de Trae un amigo se dan cuando el primer pedido del amigo se **entrega** (ya no al pagar); si ese pedido se cancela, se descuentan a los dos (sin saldos negativos) y la invitación queda pendiente; tope de `club_referido_tope_mes` = 10 amigos premiados al mes para quien invita (el amigo igual recibe su bienvenida). Nueva versión de Términos `2026-11-21`. **Aplicar junto con** la versión del sitio que trae los textos nuevos (`terminos.html`, `cuenta.js`, `Befine.legalVersion`). Prueba en seco `../20261121_18_prueba_en_seco.sql` (T01..T09). Reversa `../20261121_18_referidos_seguros_reversa.sql`.

---

## 17 · Compra como invitado desde otro navegador — `../20261120_17_pedidos_invitado.sql` (escrita y aplicada el 20-nov-2026; prueba en seco T01..T12 OK)

Incidente 19-nov-2026: una clienta pagó como invitada desde el navegador de WhatsApp y Mercado Pago la devolvió a otro navegador (sin su sesión): el pago quedó confirmado, pero la tienda mostró "No pudimos revisar tu pedido" y no pudo crear su cuenta. `pedido_vuelta(id)` muestra el resultado del pago sin sesión (número, estado, montos y correo enmascarado; 7 días) y `reclamar_pedidos_invitado()` pasa a la cuenta con correo **confirmado** las compras como invitado hechas con ese correo (pedidos, direcciones y puntos; auditado en `cambios_cliente`). **Aplicar ANTES de publicar** el sitio que las usa. Prueba en seco `../20261120_17_prueba_en_seco.sql` (T01..T12). Reversa `../20261120_17_pedidos_invitado_reversa.sql`.

---

## 16 · Dirección amigable de productos (SEO) — `../20261118_16_productos_slug.sql` (escrita y aplicada el 18-nov-2026; prueba en seco T01..T08 OK)

Auditoría SEO: `productos.slug` (único, minúsculas y guiones) con las 11 direcciones decididas por el dueño, `slug_de()` y trigger que la genera desde el nombre si el panel la deja vacía (con -2, -3 si se repite). La ficha queda en `https://aguabefine.cl/productos/<slug>` (`deploy/_redirects`: reescritura 200 a `producto.html`). **Aplicar ANTES de publicar** el sitio que lee `slug` (la versión actual no lo usa). Reversa `../20261118_16_productos_slug_reversa.sql`.

---

## 15 · Despacho gratis desde $7.000 en todas las comunas — `../20261117_15_despacho_desde_7000.sql` (escrita el 17-nov-2026, aplicada el 18-nov-2026; prueba en seco T01..T06 OK; CM-05)

Decisión del dueño: Quilicura deja de tener despacho gratis con cualquier monto y paga $2.500 bajo $7.000, igual que el Sector Norte; desde $7.000 de subtotal el envío es gratis en todas las comunas. Solo datos (`zonas_despacho`) y nueva versión de textos legales `2026-11-17`. El despacho gratis para clientes elegidos se da con un cupón personal. Prueba en seco `../20261117_15_prueba_en_seco.sql` (T01..T06). Reversa `../20261117_15_despacho_desde_7000_reversa.sql`. Se aplica junto con la versión del sitio que trae la franja "Envío gratis en pedidos desde $7.000" y la página Cómo funciona.

---

## 14 · Clientes en el panel — `../20261112_14_clientes.sql` (aplicada el 13-nov-2026; prueba en seco T01..T14 OK)

HU-23 / RF-19 ajustado por CM-03: `clientes_resumen()`, `cliente_detalle(id)` y `editar_cliente(id, datos)` (permisos `clientes.ver` / `clientes.gestionar`), auditoría en `cambios_cliente`. "Eliminar" → "Bloquear" (un cliente bloqueado no puede comprar). Prueba en seco `../20261112_14_prueba_en_seco.sql` (T01..T14). Se aplica junto con la sección Clientes del panel. Números reservados: 12 (Carlos, pg_cron) y 13 (Felipe, contacto).

---

## 07 · Fotos de productos — `../20261106_07_fotos_productos.sql` (aplicada el 06-nov-2026)

Bucket público `productos` (solo imágenes, máx. 2 MB), políticas para que solo el admin (`catalogo.gestionar`) suba o borre, y `productos.imagen_url` con la ruta del archivo grande (`*-1000.webp`). La tienda usa la versión `-400` en tarjetas y carrito. Prueba en seco T01..T05 OK, aplicada y las 20 WebP subidas de `D:\CAPSTONE\Fotos_Befine\web_productos` en Storage → productos.

---

## 02 · Reparto, WhatsApp y roles — movida a `../20261110_02_reparto_roles.sql` (10-nov-2026)

Revisada y ampliada: el chofer pasa de `pedidos.ver` (veía todos los pedidos) a `pedidos.repartir` y ve solo los pedidos **pagados** de una fecha con `reparto_del_dia()`; `marcar_reparto()` y `aviso_reparto()` devuelven el teléfono y el mensaje para WhatsApp; `equipo()`, `buscar_usuario()` y `asignar_rol()` (solo admin, auditado en `cambios_rol`). Prueba en seco `../20261110_02_prueba_en_seco.sql` (T01..T13). Se aplica junto con las secciones Reparto y Equipo y roles del panel.
---

## Aplicadas el 05-nov-2026: 03 y 05

Se movieron a `../` con su fecha (`20261105_03_*` y `20261105_05_*`). Prueba en seco T01..T07 OK antes de aplicarlas.

- **03 · Invitados + confirmación de pago:** trigger `on_auth_user_upgraded` (el invitado que crea cuenta conserva su id, pedidos y puntos) y `confirmar_pago()` (solo `service_role`, la llama el webhook `mp-webhook`): `pendiente_pago → pagado → en_preparacion`, descuenta stock, suma puntos, idempotente.
- **05 · El stock nunca frena una venta (HU-22):** `crear_pedido()` sin rechazo por stock, columna `pedidos.sobreventa` y `confirmar_pago()` con la marca de sobreventa.
- **Captcha:** activarlo en Authentication → Attack Protection **solo cuando el checkout envíe el token**; activarlo antes bloquea las compras como invitado.

---

## Aplicada el 06-nov-2026: 06

**06 · Aceptación obligatoria de Términos y Privacidad (HU-25, Ley 21.719):** `crear_pedido()` exige `p_contacto.acepta_terminos = true` y guarda `pedidos.terminos_aceptados_at` (hora del servidor) y `terminos_version` (parámetro `terminos_version`, hoy `2026-11`). Se movió a `../20261106_06_*`. Prueba en seco T01..T05 OK.
