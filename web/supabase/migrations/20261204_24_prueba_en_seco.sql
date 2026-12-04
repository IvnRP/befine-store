-- PRUEBA EN SECO de la migración 24 (la caja suma las ventas de la página web) — Befine Store
-- Requiere: 01 a 23 aplicadas.
-- Uso: pegar en UNA misma consulta del SQL Editor (1) 20261204_24_caja_ventas_web.sql y (2) este archivo,
-- sin begin/commit. Termina SIEMPRE con un error intencional: todo se deshace.
-- Muestra T01..T06. Busca la palabra FALLA: no debería aparecer.
-- Compara contra la caja de ANTES de la prueba: las ventas reales del día no afectan el resultado.

do $do$
declare
  adm uuid := gen_random_uuid(); cho uuid := gen_random_uuid(); cli uuid := gen_random_uuid();
  vb uuid; item jsonb; j jsonb; p1 uuid; p2 uuid; p3 uuid; p4 uuid; t1 int; t3 int; t4 int;
  c0 jsonb; c jsonb; cy0 jsonb; cy jsonb; d text; msg text;
  hoy date := (now() at time zone 'America/Santiago')::date;
  dir  jsonb := '{"calle":"Los Tailandeses","numero":"1156","comuna":"Quilicura"}';
  con  jsonb := '{"nombre":"Cli","telefono":"9 2401 2401","email":"cli24@correo.cl","acepta_terminos":true}';
  res text := 'RESULTADOS';
begin
  select id into vb from public.variantes_producto where sku = 'BEF-REC-20-BEFINE';
  item := jsonb_build_array(jsonb_build_object('variante_id', vb, 'cantidad', 4));
  insert into auth.users (id, email, raw_user_meta_data, is_anonymous) values
    (adm, 'adm24@correo.cl', '{"nombre":"Admin"}', false), (cho, 'cho24@correo.cl', '{"nombre":"Chofer"}', false),
    (cli, 'cli24@correo.cl', '{"nombre":"Cli"}', false);
  update public.perfiles set rol = 'admin' where id = adm;
  update public.perfiles set rol = 'chofer' where id = cho;

  -- Caja de hoy y de ayer ANTES de la prueba
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  c0 := public.caja_resumen(hoy, hoy); cy0 := public.caja_resumen(hoy - 1, hoy - 1);

  -- El cliente crea 4 pedidos web: p1 pagado hoy, p2 sin pagar, p3 pagado y luego cancelado, p4 pagado "ayer"
  perform set_config('request.jwt.claims', json_build_object('sub', cli, 'role', 'authenticated')::text, true);
  j := public.crear_pedido(item, dir, con); p1 := (j->>'id')::uuid; t1 := (j->>'total')::int;
  j := public.crear_pedido(item, dir, con); p2 := (j->>'id')::uuid;
  j := public.crear_pedido(item, dir, con); p3 := (j->>'id')::uuid; t3 := (j->>'total')::int;
  j := public.crear_pedido(item, dir, con); p4 := (j->>'id')::uuid; t4 := (j->>'total')::int;
  perform set_config('role', 'none', true);
  perform public.confirmar_pago(p1, 'PRUEBA-24-1', t1);
  perform public.confirmar_pago(p3, 'PRUEBA-24-3', t3);
  perform public.confirmar_pago(p4, 'PRUEBA-24-4', t4);
  update public.pedidos set estado = 'cancelado' where id = p3;
  update public.historial_pedido set created_at = created_at - interval '1 day' where pedido_id = p4;

  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  c := public.caja_resumen(hoy, hoy); cy := public.caja_resumen(hoy - 1, hoy - 1);
  perform set_config('role', 'none', true);

  -- T01: un pedido web pagado hoy suma en la caja de hoy aunque NO esté entregado
  d := '';
  if (c->'totales'->>'pedidos_web')::int - (c0->'totales'->>'pedidos_web')::int <> t1 then d := d || 'pedidos_web; '; end if;
  if (c->'totales'->>'n_pedidos_web')::int - (c0->'totales'->>'n_pedidos_web')::int <> 1 then d := d || 'n_pedidos_web; '; end if;
  if (c->'totales'->>'mercado_pago')::int - (c0->'totales'->>'mercado_pago')::int <> t1 then d := d || 'mercado_pago; '; end if;
  if (c->'totales'->>'total')::int - (c0->'totales'->>'total')::int <> t1 then d := d || 'total; '; end if;
  if (c->'totales'->>'efectivo')::int <> (c0->'totales'->>'efectivo')::int then d := d || 'tocó efectivo; '; end if;
  res := res || chr(10) || 'T01 pedido web pagado hoy (en preparación) suma en Mercado Pago y en el total: ' ||
    case when d = '' and exists (select 1 from public.pedidos where id = p1 and estado = 'en_preparacion') then 'OK' else 'FALLA ' || d end;

  -- T02: sin pagar y cancelado no suman (ya incluido en T01: la diferencia fue exactamente t1)
  res := res || chr(10) || 'T02 pedidos sin pagar o cancelados no suman: ' ||
    case when (c->'totales'->>'n_pedidos_web')::int - (c0->'totales'->>'n_pedidos_web')::int = 1
              and exists (select 1 from public.pedidos where id = p2 and estado = 'pendiente_pago')
              and exists (select 1 from public.pedidos where id = p3 and estado = 'cancelado')
         then 'OK' else 'FALLA' end;

  -- T03: cuenta el día del pago (p4 pagado ayer aparece en la caja de ayer, no en la de hoy)
  res := res || chr(10) || 'T03 cada venta web cuenta el día en que se pagó: ' ||
    case when (cy->'totales'->>'pedidos_web')::int - (cy0->'totales'->>'pedidos_web')::int = t4 then 'OK'
         else 'FALLA ayer=' || ((cy->'totales'->>'pedidos_web')::int - (cy0->'totales'->>'pedidos_web')::int) end;

  -- T04: aparece como "Página web (Mercado Pago)" en la tabla por chofer
  res := res || chr(10) || 'T04 fila "Página web (Mercado Pago)" en la tabla por chofer: ' ||
    case when exists (select 1 from jsonb_array_elements(c->'por_chofer') x
                       where x->>'chofer' = 'Página web (Mercado Pago)' and x->>'chofer_id' is null
                         and (x->>'mercado_pago')::int >= t1)
         then 'OK' else 'FALLA ' || (c->'por_chofer')::text end;

  -- T05: al filtrar por un chofer no se suman las ventas web; las anotadas del chofer sí
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', cho, 'role', 'authenticated')::text, true);
  perform public.registrar_venta_reparto(item, 'efectivo', 'Calle 1, Quilicura');
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  c := public.caja_resumen(hoy, hoy, cho);
  perform set_config('role', 'none', true);
  res := res || chr(10) || 'T05 con el filtro por chofer solo salen sus ventas (sin la web): ' ||
    case when (c->'totales'->>'pedidos_web')::int = 0 and (c->'totales'->>'n_ventas_chofer')::int = 1
              and (c->'totales'->>'efectivo')::int = (c->'totales'->>'total')::int
         then 'OK' else 'FALLA ' || (c->'totales')::text end;

  -- T06: la función interna no se puede llamar desde la API; el chofer sigue sin ver la caja
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', cho, 'role', 'authenticated')::text, true);
  msg := '';
  begin perform * from public._ventas_web_rango(hoy, hoy); msg := msg || '_ventas_web_rango abierta; '; exception when others then null; end;
  begin perform public.caja_resumen(hoy, hoy); msg := msg || 'chofer vio la caja; '; exception when others then null; end;
  perform set_config('role', 'none', true);
  res := res || chr(10) || 'T06 función interna cerrada y caja solo para el admin: ' || case when msg = '' then 'OK' else 'FALLA ' || msg end;

  raise exception 'PRUEBA EN SECO 24 (todo se deshace): %', res;
end $do$;
