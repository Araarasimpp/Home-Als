-- Prueba (solo modo "probar": todo se deshace al final).
\i supabase/sql/2026-12-13_deshacer_cancelacion.sql

do $$
declare
  v_admin uuid; v_ped uuid; v_p public.pedidos; v_stock_antes int; v_stock_desp int; v_prod uuid; v_cant int; v_ok boolean;
begin
  select id into v_admin from public.profiles where 'admin' = any (roles::text[]) and activo order by created_at limit 1;
  update public.profiles set role = 'admin' where id = v_admin;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);

  select id into v_ped from public.pedidos where estado = 'cancelado' and canal = 'domicilio' order by created_at desc limit 1;
  raise notice 'pedido cancelado de prueba: %', v_ped;
  select producto_id, sum(cantidad) into v_prod, v_cant from public.pedido_items where pedido_id = v_ped group by producto_id limit 1;
  -- Que alcance el stock para la prueba
  update public.productos set stock = greatest(stock, v_cant + 5) where id in (select producto_id from public.pedido_items where pedido_id = v_ped);
  select stock into v_stock_antes from public.productos where id = v_prod;

  perform public.deshacer_cancelacion(v_ped);
  select * into v_p from public.pedidos where id = v_ped;
  select stock into v_stock_desp from public.productos where id = v_prod;
  raise notice 'estado=% alistado=% domiciliario=% stock % -> %', v_p.estado, v_p.alistado_at is not null, v_p.domiciliario_id, v_stock_antes, v_stock_desp;
  assert v_p.estado::text = 'pendiente' and v_p.alistado_at is not null and v_p.domiciliario_id is null, 'vuelve a alistados';
  assert v_stock_desp = v_stock_antes - v_cant, 'descuenta stock';

  -- Dos veces: no deja
  v_ok := false;
  begin perform public.deshacer_cancelacion(v_ped); exception when others then v_ok := true; raise notice 'bloqueado: %', sqlerrm; end;
  assert v_ok, 'solo cancelados';

  -- Sin stock: no deja
  perform public.cancelar_pedido(v_ped);
  update public.productos set stock = 0 where id = v_prod;
  v_ok := false;
  begin perform public.deshacer_cancelacion(v_ped); exception when others then v_ok := true; raise notice 'sin stock: %', sqlerrm; end;
  assert v_ok, 'sin stock';

  raise notice 'PRUEBA DESHACER OK';
end $$;
