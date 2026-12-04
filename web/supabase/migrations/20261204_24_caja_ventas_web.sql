-- =====================================================================
-- Migración 24: la caja suma las ventas de la página web
-- Proyecto:  Befine Store (Supabase tbnevbvvwwzpnowxqyps)
-- Historia:  Pedido del dueño 4-dic-2026. La caja (Ventas y caja) solo sumaba los pedidos web ENTREGADOS
--            y marcados por un chofer; como las ventas en efectivo, tarjeta y transferencia se anotan a mano,
--            los pedidos web casi no aparecían. Ahora la caja muestra las ventas COMPLETAS del negocio:
--            anotadas a mano + pedidos fuera de la página entregados + pedidos web PAGADOS.
-- Requiere:  01 a 23 aplicadas.
-- Reversa:   20261204_24_caja_ventas_web_reversa.sql
-- Prueba:    20261204_24_prueba_en_seco.sql (24 + prueba; T01..T06)
--
-- Reglas:
--   * Un pedido web cuenta el día en que se pagó (hora de Santiago), esté en preparación, en camino o
--     entregado. No cuentan los pendientes de pago ni los cancelados (ni los premios canjeados: total $0).
--   * Las ventas web no son de un chofer: aparecen como "Página web (Mercado Pago)" y no se suman al
--     filtrar por chofer. Las anotadas a mano (efectivo, tarjeta, transferencia) no cambian.
-- =====================================================================

-- Pedidos web pagados en un rango (día del pago, hora de Santiago)
create or replace function public._ventas_web_rango(p_desde date, p_hasta date)
returns table (pedido_id uuid, numero bigint, fecha date, total integer, unidades integer)
language sql stable security definer set search_path = public as $$
  select p.id, p.numero, (x.pagado_at at time zone 'America/Santiago')::date, p.total,
         (select coalesce(sum(d.cantidad), 0)::int from public.detalle_pedido d where d.pedido_id = p.id)
    from public.pedidos p
    cross join lateral (
      select coalesce((select min(h.created_at) from public.historial_pedido h
                        where h.pedido_id = p.id and h.estado_nuevo = 'pagado'),
                      (select min(pg.fecha_pago) from public.pagos pg
                        where pg.pedido_id = p.id and pg.estado = 'aprobado'),
                      p.created_at) as pagado_at) x
   where p.canal = 'web'
     and p.estado in ('pagado', 'en_preparacion', 'en_ruta', 'entregado')
     and p.total > 0
     and (x.pagado_at at time zone 'America/Santiago')::date between p_desde and p_hasta;
$$;
revoke execute on function public._ventas_web_rango(date, date) from public, anon, authenticated;

-- Caja: anotadas + fuera de la página entregados + web pagados
CREATE OR REPLACE FUNCTION public.caja_resumen(p_desde date, p_hasta date, p_chofer uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.tiene_permiso('caja.ver') then
    raise exception 'No tienes permiso para ver la caja.' using errcode = '42501';
  end if;
  if p_desde is null or p_hasta is null or p_hasta < p_desde then raise exception 'Elige un rango de fechas válido.'; end if;
  if p_hasta - p_desde > 370 then raise exception 'El rango máximo es de un año.'; end if;
  return (
    with mov as (   -- cada venta anotada y cada pedido entregado como un "movimiento" de caja
      select 'venta'::text as origen, v.fecha, v.chofer_id, v.metodo_pago as metodo, v.total,
             (select coalesce(sum(i.cantidad), 0)::int from public.ventas_reparto_items i where i.venta_id = v.id) as unidades
        from public.ventas_reparto v
       where v.anulada_at is null and v.fecha between p_desde and p_hasta and (p_chofer is null or v.chofer_id = p_chofer)
      union all
      -- Pedidos fuera de la página: cuentan el día en que se entregan, para el chofer que los entregó
      select 'fuera_pagina', e.fecha, e.chofer_id, e.metodo, e.total, e.unidades
        from public._entregas_rango(p_desde, p_hasta, p_chofer) e
       where e.canal <> 'web'
      union all
      -- Migración 24: ventas de la página web (Mercado Pago) el día en que se PAGAN, se entreguen o no.
      -- No son de ningún chofer: con el filtro por chofer no se suman.
      select 'web', w.fecha, null::uuid, 'mercado_pago', w.total, w.unidades
        from public._ventas_web_rango(p_desde, p_hasta) w
       where p_chofer is null
    )
    select jsonb_build_object(
      'desde', p_desde, 'hasta', p_hasta,
      'totales', (select jsonb_build_object(
          'total', coalesce(sum(total), 0), 'movimientos', count(*), 'unidades', coalesce(sum(unidades), 0),
          'efectivo', coalesce(sum(total) filter (where metodo = 'efectivo'), 0),
          'transferencia', coalesce(sum(total) filter (where metodo = 'transferencia'), 0),
          'tarjeta', coalesce(sum(total) filter (where metodo = 'tarjeta'), 0),
          'mercado_pago', coalesce(sum(total) filter (where metodo = 'mercado_pago'), 0),
          'ventas_chofer', coalesce(sum(total) filter (where origen = 'venta'), 0),
          'n_ventas_chofer', count(*) filter (where origen = 'venta'),
          'pedidos_web', coalesce(sum(total) filter (where origen = 'web'), 0),
          'n_pedidos_web', count(*) filter (where origen = 'web'),
          'pedidos_fuera', coalesce(sum(total) filter (where origen = 'fuera_pagina'), 0),
          'n_pedidos_fuera', count(*) filter (where origen = 'fuera_pagina')) from mov),
      'por_dia', (select coalesce(jsonb_agg(d order by d->>'fecha'), '[]'::jsonb) from (
          select jsonb_build_object('fecha', fecha, 'total', sum(total), 'movimientos', count(*), 'unidades', sum(unidades),
                   'efectivo', coalesce(sum(total) filter (where metodo = 'efectivo'), 0),
                   'ventas_chofer', coalesce(sum(total) filter (where origen = 'venta'), 0),
                   'pedidos', coalesce(sum(total) filter (where origen <> 'venta'), 0)) d
            from mov group by fecha) x),
      'por_chofer', (select coalesce(jsonb_agg(c order by (c->>'total')::int desc), '[]'::jsonb) from (
          select jsonb_build_object('chofer_id', m.chofer_id,
                   'chofer', case when m.chofer_id is null then 'Página web (Mercado Pago)' else coalesce(pf.nombre, 'Sin registrar') end,
                   'total', sum(m.total), 'movimientos', count(*), 'unidades', sum(m.unidades),
                   'efectivo', coalesce(sum(m.total) filter (where m.metodo = 'efectivo'), 0),
                   'transferencia', coalesce(sum(m.total) filter (where m.metodo = 'transferencia'), 0),
                   'tarjeta', coalesce(sum(m.total) filter (where m.metodo = 'tarjeta'), 0),
                   'mercado_pago', coalesce(sum(m.total) filter (where m.metodo = 'mercado_pago'), 0)) c
            from mov m left join public.perfiles pf on pf.id = m.chofer_id group by m.chofer_id, pf.nombre) y),
      'choferes', (select coalesce(jsonb_agg(jsonb_build_object('id', pf.id, 'nombre', pf.nombre) order by pf.nombre), '[]'::jsonb)
                     from public.perfiles pf
                    where pf.activo and (pf.rol = 'admin' or exists (select 1 from public.rol_permisos rp
                                          where rp.rol_id = pf.rol and rp.permiso in ('pedidos.registrar', 'pedidos.repartir')))),
      'ventas', public._ventas_lista(p_desde, p_hasta, p_chofer))
  );
end;
$function$

;

do $reg$
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    execute $q$insert into supabase_migrations.schema_migrations (version, name)
               values ('20261204000024', '24_caja_ventas_web') on conflict do nothing$q$;
  end if;
exception when others then
  raise notice 'No se pudo registrar en schema_migrations: %', sqlerrm;
end;
$reg$;
