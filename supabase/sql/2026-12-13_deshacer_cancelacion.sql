-- Home ALS · 2026-12-13 · Deshacer la cancelación de un pedido.
--
-- Un pedido cancelado (a domicilio) vuelve a "Alistados": estado pendiente y
-- alistado ahora, sin domiciliario (se le asigna de nuevo). Como al cancelar se
-- devolvió el stock, aquí se vuelve a descontar; si ya no alcanza, no deja.
-- Sin begin/commit: el workflow "SQL en Supabase" lo envuelve en una transacción.

create or replace function public.deshacer_cancelacion(p_pedido_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_ped public.pedidos;
  v_falta text;
begin
  if public.current_role()::text not in ('admin', 'despachador') then
    raise exception 'No tienes permiso para deshacer cancelaciones';
  end if;

  select * into v_ped from public.pedidos where id = p_pedido_id for update;
  if not found then raise exception 'El pedido no existe'; end if;
  if v_ped.estado::text <> 'cancelado' then raise exception 'Este pedido no está cancelado'; end if;
  if v_ped.canal = 'local' then raise exception 'Las ventas del local no se pueden reactivar'; end if;

  -- ¿Alcanza el stock? (se bloquean los productos para que nadie lo gaste al tiempo)
  perform 1 from public.productos prod
   where prod.id in (select producto_id from public.pedido_items where pedido_id = p_pedido_id)
   for update;
  select string_agg(prod.nombre || ' (quedan ' || prod.stock || ', se necesitan ' || x.cant || ')', ', ')
    into v_falta
    from (select producto_id, sum(cantidad) as cant from public.pedido_items
           where pedido_id = p_pedido_id group by producto_id) x
    join public.productos prod on prod.id = x.producto_id
   where prod.stock < x.cant;
  if v_falta is not null then
    raise exception 'No hay stock suficiente: %', v_falta;
  end if;

  perform set_config('homeals.origen', 'pedido', true);
  update public.productos prod
     set stock = prod.stock - x.cant, updated_at = now()
    from (select producto_id, sum(cantidad) as cant from public.pedido_items
           where pedido_id = p_pedido_id group by producto_id) x
   where prod.id = x.producto_id;

  -- Primero vuelve a pendiente (sin domiciliario ni cuadre) y luego se alista:
  -- el disparador de alistamiento solo deja alistar pedidos pendientes.
  update public.pedidos
     set estado = 'pendiente', domiciliario_id = null, cuadre_id = null, alistado_at = null
   where id = p_pedido_id;
  update public.pedidos set alistado_at = now() where id = p_pedido_id;

  perform public.avisar_usuario(v_ped.vendedor_id, 'pedido_reactivado',
    'Se reactivó el pedido #' || v_ped.numero,
    v_ped.cliente_nombre || coalesce(', ' || v_ped.barrio, '') || ' · vuelve a alistados', '/vendedor');
end;
$$;

revoke all on function public.deshacer_cancelacion(uuid) from public, anon;
grant execute on function public.deshacer_cancelacion(uuid) to authenticated;
