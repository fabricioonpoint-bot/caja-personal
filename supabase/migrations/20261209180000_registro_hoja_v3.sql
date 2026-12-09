-- Hoja "Registro de cuentas" versión 3 (09/12/2026)
-- registro_usuarios agrega nombres, apellidos, fecha de nacimiento, planes pedidos (interes) y si la cuenta
-- está suspendida. Sigue sin montos. registro_guardar acepta nombres y apellidos (versión 3 del script)
-- y mantiene el formato anterior (nombre, edad, teléfono) para la hoja que aún no se actualiza.

create or replace function public.registro_usuarios(p_clave text) returns json
language plpgsql stable security definer set search_path to '' as $function$
begin
  if not public._clave_registro_ok(p_clave) then raise exception 'Clave de la hoja no válida'; end if;
  return (select coalesce(json_agg(x order by x.registro), '[]'::json) from (
    select u.id, coalesce(f.nombre, u.raw_user_meta_data->>'nombre', '') as nombre, f.nombres, f.apellidos, f.fecha_nacimiento,
           f.edad, coalesce(f.telefono, '') as telefono, u.email as correo,
           coalesce(f.usos, '{}') as usos, coalesce(f.interes_usos, '{}') as interes, coalesce(f.origen, '') as origen,
           coalesce(f.acepta_datos, false) as acepta_datos,
           u.created_at as registro, u.email_confirmed_at is not null as confirmado, u.last_sign_in_at as ultimo_ingreso,
           (u.banned_until is not null and u.banned_until > now()) as suspendida,
           coalesce(f.updated_at, u.created_at) as actualizado,
           (select count(*) from public.movimientos m where m.user_id = u.id) as movimientos,
           (select max(m.fecha) from public.movimientos m where m.user_id = u.id) as ultimo_movimiento,
           null::numeric as ingresos, null::numeric as gastos, null::numeric as saldo,
           exists (select 1 from public.claves_atajo k where k.user_id = u.id) as atajo,
           exists (select 1 from public.claves_lectura k where k.user_id = u.id) as hoja,
           exists (select 1 from public.administradores a where a.user_id = u.id) as admin,
           null::text as hoja_id, null::text as hoja_url, null::text as hoja_estado, null::text as hoja_nota,
           false as necesita_hoja,
           coalesce(f.nombre, '') || '|' || coalesce(f.telefono, '') || '|' || coalesce(f.edad::text, '') as huella
      from auth.users u left join public.perfiles f on f.user_id = u.id) x);
end $function$;

create or replace function public.registro_guardar(p_clave text, p_filas jsonb) returns json
language plpgsql security definer set search_path to '' as $function$
declare f jsonb; v_id uuid; v_edad integer; v_res jsonb := '[]'::jsonb; v_e text; v_nom text; v_ape text;
begin
  if not public._clave_registro_ok(p_clave) then raise exception 'Clave de la hoja no válida'; end if;
  if jsonb_typeof(p_filas) <> 'array' or jsonb_array_length(p_filas) > 500 then raise exception 'Formato no válido'; end if;
  for f in select * from jsonb_array_elements(p_filas) loop
    begin
      v_id := (f->>'id')::uuid;
      if not exists (select 1 from auth.users u where u.id = v_id) then raise exception 'Esa cuenta ya no existe'; end if;
      if f ? 'nombres' then
        -- Versión 3: nombres, apellidos y teléfono (el nombre completo y la edad los calcula la base)
        v_nom := nullif(regexp_replace(trim(coalesce(f->>'nombres', '')), '\s+', ' ', 'g'), '');
        v_ape := nullif(regexp_replace(trim(coalesce(f->>'apellidos', '')), '\s+', ' ', 'g'), '');
        if v_nom is null or length(v_nom) < 2 then raise exception 'Escribe los nombres'; end if;
        insert into public.perfiles (user_id, nombres, apellidos, telefono, origen) values (v_id, left(v_nom, 60), left(v_ape, 60), left(f->>'telefono', 30), 'administrador')
        on conflict (user_id) do update set nombres = excluded.nombres, apellidos = excluded.apellidos, telefono = excluded.telefono;
        update auth.users set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb)
               || jsonb_build_object('nombre', trim(v_nom || ' ' || coalesce(v_ape, '')), 'nombres', v_nom, 'apellidos', v_ape)
         where id = v_id;
      else
        -- Versión 2 de la hoja: nombre, edad y teléfono
        v_e := nullif(trim(coalesce(f->>'edad', '')), '');
        if v_e is not null and (v_e !~ '^\d{1,3}$' or v_e::int not between 14 and 120) then raise exception 'La edad debe ser un número entre 14 y 120'; end if;
        v_edad := v_e::int;
        insert into public.perfiles (user_id, nombre, edad, telefono, origen) values (v_id, left(f->>'nombre', 120), v_edad, left(f->>'telefono', 30), 'administrador')
        on conflict (user_id) do update set nombre = excluded.nombre, edad = excluded.edad, telefono = excluded.telefono;
        update auth.users set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object('nombre', nullif(trim(f->>'nombre'), ''))
         where id = v_id and nullif(trim(f->>'nombre'), '') is not null;
      end if;
      v_res := v_res || jsonb_build_object('id', v_id, 'ok', true);
    exception when others then
      v_res := v_res || jsonb_build_object('id', f->>'id', 'ok', false, 'error', sqlerrm);
    end;
  end loop;
  return v_res;
end $function$;
