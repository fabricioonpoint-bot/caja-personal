-- Registro en 3 pasos (09/12/2026)
-- 1) Tus datos: nombres, apellidos, fecha de nacimiento, celular y correo.
-- 2) Tu plan: Personal activo; Taxista, Maestro de obra y Vendedor "en preparación" con "Avísame" (interes_usos).
-- 3) Contraseña y aviso de privacidad.
-- La web manda en los datos del registro: nombre (nombres + apellidos), nombres, apellidos, fecha_nacimiento,
-- edad (calculada, por compatibilidad), telefono, usos, interes_usos y acepta_datos.

alter table public.perfiles
  add column if not exists nombres text check (nombres is null or length(nombres) <= 60),
  add column if not exists apellidos text check (apellidos is null or length(apellidos) <= 60),
  add column if not exists fecha_nacimiento date,
  add column if not exists interes_usos text[] not null default '{}';

-- Completa el perfil: nombre = nombres + apellidos, edad sale de la fecha de nacimiento,
-- interes_usos solo acepta los planes que existen. Lo demás igual que antes.
create or replace function public._perfil_completar() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  new.updated_at := now();
  select u.email into new.correo from auth.users u where u.id = new.user_id;
  new.usos := coalesce((select array_agg(p.plantilla order by p.plantilla) from public.plantillas_usuario p where p.user_id = new.user_id and p.activa), '{}');
  if tg_op = 'UPDATE' then new.origen := old.origen; new.created_at := old.created_at; end if;
  if auth.uid() is not null then
    if tg_op = 'UPDATE' then
      new.hoja_id := old.hoja_id; new.hoja_url := old.hoja_url; new.hoja_estado := old.hoja_estado;
      new.hoja_nota := old.hoja_nota; new.hoja_creada := old.hoja_creada;
    else
      new.hoja_id := null; new.hoja_url := null; new.hoja_estado := null; new.hoja_nota := null; new.hoja_creada := null;
    end if;
  end if;
  if new.acepta_datos and new.acepta_datos_en is null then new.acepta_datos_en := now(); end if;
  new.nombres := nullif(regexp_replace(trim(coalesce(new.nombres, '')), '\s+', ' ', 'g'), '');
  new.apellidos := nullif(regexp_replace(trim(coalesce(new.apellidos, '')), '\s+', ' ', 'g'), '');
  if new.nombres is not null or new.apellidos is not null then
    new.nombre := trim(coalesce(new.nombres, '') || ' ' || coalesce(new.apellidos, ''));
  end if;
  if new.fecha_nacimiento is not null then
    if new.fecha_nacimiento > current_date or new.fecha_nacimiento < date '1900-01-01' then new.fecha_nacimiento := null;
    else
      new.edad := extract(year from age(current_date, new.fecha_nacimiento))::int;
      if new.edad not between 14 and 120 then new.edad := null; end if;
    end if;
  end if;
  new.interes_usos := coalesce((select array_agg(distinct x order by x) from unnest(new.interes_usos) as x where x in ('taxista','obra','vendedor')), '{}');
  new.nombre := nullif(trim(new.nombre), ''); new.telefono := nullif(trim(new.telefono), '');
  return new;
end $$;
revoke execute on function public._perfil_completar() from public, anon, authenticated;

-- Al registrarse: guarda los datos nuevos (si faltan, el perfil se crea igual; nunca impide el registro)
create or replace function public.crear_categorias_iniciales()
returns trigger language plpgsql security definer set search_path to '' as $function$
declare v_m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb); v_usos jsonb := v_m -> 'usos'; v_p text;
        v_edad integer; v_nac date; v_int text[];
begin
  begin
    v_edad := case when (v_m->>'edad') ~ '^\d{1,3}$' and (v_m->>'edad')::int between 14 and 120 then (v_m->>'edad')::int end;
    v_nac := case when (v_m->>'fecha_nacimiento') ~ '^\d{4}-\d{2}-\d{2}$' then (v_m->>'fecha_nacimiento')::date end;
    v_int := case when jsonb_typeof(v_m->'interes_usos') = 'array'
                  then array(select jsonb_array_elements_text(v_m->'interes_usos')) else '{}' end;
    insert into public.perfiles (user_id, nombre, nombres, apellidos, fecha_nacimiento, edad, telefono, interes_usos, origen, acepta_datos)
    values (new.id, left(v_m->>'nombre', 120), left(v_m->>'nombres', 60), left(v_m->>'apellidos', 60), v_nac, v_edad,
            left(v_m->>'telefono', 30), v_int,
            case when v_usos is null then 'administrador' else 'web' end, coalesce((v_m->>'acepta_datos')::boolean, false))
    on conflict (user_id) do nothing;
  exception when others then
    begin  -- si algún dato nuevo falla, al menos el perfil básico
      insert into public.perfiles (user_id, nombre, edad, telefono, origen, acepta_datos)
      values (new.id, left(v_m->>'nombre', 120), v_edad, left(v_m->>'telefono', 30),
              case when v_usos is null then 'administrador' else 'web' end, coalesce((v_m->>'acepta_datos')::boolean, false))
      on conflict (user_id) do nothing;
    exception when others then null;
    end;
  end;
  if v_usos is not null and jsonb_typeof(v_usos) = 'array' then
    begin
      perform public._copiar_plantilla(new.id, 'personal');
      for v_p in select distinct x from jsonb_array_elements_text(v_usos) as x where x in ('taxista','obra','vendedor') loop
        perform public._copiar_plantilla(new.id, v_p);
      end loop;
      return new;
    exception when others then null;
    end;
  end if;
  insert into public.categorias (user_id, tipo, nombre)
  select new.id, c.tipo, c.nombre from (values
    ('Ingreso','Efectivo a cuenta'),('Ingreso','Depósitos / Yape a cuenta'),('Ingreso','Depósito a cuenta'),
    ('Ingreso','Pago recibido'),('Ingreso','Transferencia recibida'),
    ('Gasto','Alimentos'),('Gasto','Compras personales'),('Gasto','Material de trabajo'),
    ('Gasto','Depósitos / Yape a terceros'),('Gasto','Efectivo a terceros'),('Gasto','Efectivo para mí'),
    ('Gasto','Transferencia a mi cuenta'),('Gasto','Otros gastos')
  ) as c(tipo, nombre)
  on conflict do nothing;
  return new;
end; $function$;
