-- REVERSA de la migración 24 (la caja suma las ventas de la página web) — Befine Store
-- Deja la caja como en la 23 (web solo si fue entregado por un chofer). Pegar completo y ejecutar.
begin;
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
      select case when e.canal = 'web' then 'web' else 'fuera_pagina' end, e.fecha, e.chofer_id, e.metodo, e.total, e.unidades
        from public._entregas_rango(p_desde, p_hasta, p_chofer) e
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
          select jsonb_build_object('chofer_id', m.chofer_id, 'chofer', coalesce(pf.nombre, 'Sin registrar'),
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
drop function if exists public._ventas_web_rango(date, date);
do $reg$
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    execute $q$delete from supabase_migrations.schema_migrations where version = '20261204000024'$q$;
  end if;
end;
$reg$;
commit;
