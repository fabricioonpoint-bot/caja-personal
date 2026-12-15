-- Ventas · sincronización del catálogo con la hoja de inventario (INVENTARIO DATOS).
-- La hoja de Google manda cada pocos minutos su inventario completo con la clave de hoja.
--   · Prenda nueva en la hoja            → se crea en el catálogo con el stock que tiene la hoja.
--   · Cambio de datos o precio en la hoja → se actualiza la ficha (solo cuando cambió en la hoja).
--   · Cambio de stock a mano en la hoja   → entra como ajuste ("Desde la hoja de inventario").
--   · Prenda eliminada de la hoja         → queda inactiva (no se borra su historial).
-- Y devuelve a la hoja los ajustes hechos aquí con "Ajustar", para que la hoja sume lo mismo.
-- Las ventas no viajan por aquí: siguen llegando por MOVIMIENTOS con su "Código producto".

alter table public.ventas_productos add column if not exists hoja_base numeric(12,2);   -- último "Stock histórico" visto en la hoja
alter table public.ventas_productos add column if not exists hoja_huella text;          -- huella de los datos de la hoja
alter table public.ventas_ajustes add column if not exists origen text not null default 'plataforma';
alter table public.ventas_ajustes add column if not exists hoja_aplicado boolean not null default false;
update public.ventas_ajustes set hoja_aplicado = true where not hoja_aplicado and created_at < now();

create or replace function public.cg_inventario(p_clave text, p_productos jsonb, p_negocio text default 'Swagg Drip')
returns json
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := public._usuario_de_clave_hoja(p_clave);
  v_neg uuid;
  r jsonb;
  v_p public.ventas_productos%rowtype;
  v_base numeric;
  v_hoy date := (now() at time zone 'America/Lima')::date;
  v_codigos text[];
  v_nuevos int := 0; v_act int := 0; v_aj int := 0; v_bajas int := 0;
  v_quitar uuid[];
  v_aviso text := '';
  v_devueltos json;
begin
  if jsonb_typeof(p_productos) <> 'array' or jsonb_array_length(p_productos) > 3000 then
    raise exception 'Inventario no válido';
  end if;
  select id into v_neg from public.ventas_negocios
   where user_id = v_uid and lower(nombre) = lower(coalesce(nullif(p_negocio, ''), 'Swagg Drip'))
   order by created_at limit 1;
  if v_neg is null then
    insert into public.ventas_negocios (user_id, nombre) values (v_uid, coalesce(nullif(p_negocio, ''), 'Swagg Drip')) returning id into v_neg;
  end if;

  select coalesce(array_agg(distinct x->>'codigo'), '{}') into v_codigos
    from jsonb_array_elements(p_productos) x where coalesce(x->>'codigo', '') <> '';

  for r in select * from jsonb_array_elements(p_productos) loop
    continue when coalesce(r->>'codigo', '') = '';
    v_base := coalesce(nullif(r->>'base', '')::numeric, 0);
    select * into v_p from public.ventas_productos
     where negocio_id = v_neg and codigo = r->>'codigo' order by created_at limit 1;

    if v_p.id is null then
      insert into public.ventas_productos (user_id, negocio_id, tipo, codigo, nombre, marca, genero, categoria, talla, color, condicion,
                                           precio, costo, stock_inicial, corte, notas, hoja_base, hoja_huella)
      values (v_uid, v_neg, 'prenda', r->>'codigo', coalesce(nullif(r->>'nombre', ''), r->>'codigo'), nullif(r->>'marca', ''),
              nullif(r->>'genero', ''), nullif(r->>'categoria', ''), nullif(r->>'talla', ''), nullif(r->>'color', ''), nullif(r->>'condicion', ''),
              nullif(r->>'precio', '')::numeric, nullif(r->>'costo', '')::numeric, coalesce(nullif(r->>'stock', '')::numeric, 0), now(),
              nullif(r->>'notas', ''), v_base, r->>'huella');
      v_nuevos := v_nuevos + 1;
      continue;
    end if;

    -- Datos de la ficha: solo si cambiaron en la hoja desde la última vez (la primera vez se adopta lo que hay)
    if v_p.hoja_huella is not null and v_p.hoja_huella is distinct from r->>'huella' then
      update public.ventas_productos set
        nombre = coalesce(nullif(r->>'nombre', ''), nombre), marca = nullif(r->>'marca', ''), genero = nullif(r->>'genero', ''),
        categoria = nullif(r->>'categoria', ''), talla = nullif(r->>'talla', ''), color = nullif(r->>'color', ''),
        condicion = nullif(r->>'condicion', ''), precio = nullif(r->>'precio', '')::numeric, costo = nullif(r->>'costo', '')::numeric,
        notas = nullif(r->>'notas', ''), updated_at = now()
      where id = v_p.id;
      v_act := v_act + 1;
    end if;

    -- Stock cambiado a mano en la hoja → ajuste
    if v_p.hoja_base is not null and v_base <> v_p.hoja_base then
      insert into public.ventas_ajustes (user_id, producto_id, fecha, cantidad, motivo, nota, origen, hoja_aplicado)
      values (v_uid, v_p.id, v_hoy, v_base - v_p.hoja_base, 'Ajuste', 'Desde la hoja de inventario', 'hoja', true);
      v_aj := v_aj + 1;
    end if;

    update public.ventas_productos set
      hoja_base = v_base, hoja_huella = r->>'huella',
      activo = true, updated_at = case when activo then updated_at else now() end
    where id = v_p.id and (hoja_base is distinct from v_base or hoja_huella is distinct from r->>'huella' or not activo);
  end loop;

  -- Prendas que ya no están en la hoja → inactivas (con tope por seguridad)
  select coalesce(array_agg(id), '{}') into v_quitar from public.ventas_productos
   where negocio_id = v_neg and activo and hoja_base is not null and not (codigo = any (v_codigos));
  if cardinality(v_quitar) > 10 then
    v_aviso := 'No se desactivó nada: faltan ' || cardinality(v_quitar) || ' prendas de golpe en la hoja. Si es intencional, elimínalas de a pocas.';
  elsif cardinality(v_quitar) > 0 then
    update public.ventas_productos set activo = false, updated_at = now() where id = any (v_quitar);
    v_bajas := cardinality(v_quitar);
  end if;

  -- Ajustes hechos en la plataforma que la hoja todavía no tiene
  with pend as (
    select a.id, a.cantidad, a.motivo, a.nota, a.fecha, p.id as pid, p.codigo
      from public.ventas_ajustes a join public.ventas_productos p on p.id = a.producto_id
     where p.negocio_id = v_neg and a.user_id = v_uid and a.origen <> 'hoja' and not a.hoja_aplicado
       and p.hoja_base is not null and p.codigo = any (v_codigos)
     for update of a
  ), marca as (
    update public.ventas_ajustes a set hoja_aplicado = true from pend where a.id = pend.id returning pend.*
  ), suma as (
    update public.ventas_productos p set hoja_base = p.hoja_base + s.total
      from (select pid, sum(cantidad) total from marca group by pid) s where p.id = s.pid returning p.id
  )
  select coalesce(json_agg(json_build_object('codigo', m.codigo, 'cantidad', m.cantidad, 'motivo', m.motivo, 'nota', m.nota, 'fecha', m.fecha)
                  order by m.fecha), '[]'::json)
    into v_devueltos from marca m where (select count(*) from suma) >= 0;

  return json_build_object('ok', true, 'nuevos', v_nuevos, 'actualizados', v_act, 'ajustes', v_aj, 'bajas', v_bajas,
                           'aviso', v_aviso, 'desde_plataforma', v_devueltos, 'ahora', now());
end;
$function$;

revoke all on function public.cg_inventario(text, jsonb, text) from public;
grant execute on function public.cg_inventario(text, jsonb, text) to anon, authenticated;
