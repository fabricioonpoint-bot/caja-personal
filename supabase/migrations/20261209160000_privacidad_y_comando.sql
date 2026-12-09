-- Privacidad y Comando de la caja (09/12/2026)
-- El administrador solo ve los datos de cada cuenta (nombre, contacto, plan, estado y actividad).
-- Nunca montos, saldos ni movimientos. La hoja de cálculo de cada persona vive en su propio Google Drive.
--
-- 1) admin_cuentas, cuentas_hoja y registro_usuarios dejan de devolver montos (las columnas quedan vacías
--    para no romper la hoja ya conectada). registro_usuarios deja de pedir hojas de datos nuevas.
-- 2) hoja_movimientos se desactiva: ya no se copian movimientos a hojas del Drive del administrador.
-- 3) comando_cuentas: la lista del Comando de la caja, sin montos.
-- 4) Clave de lectura personal ("leer_…"): la genera cada persona para su propia hoja (=IMPORTDATA).

-- 0) Tabla de claves de lectura (la usan las funciones de abajo) ------------------------------------
create table if not exists public.claves_lectura (
  user_id uuid primary key references auth.users(id) on delete cascade,
  clave_hash text not null unique,
  pista text not null,
  created_at timestamptz not null default now(),
  ultimo_uso timestamptz
);
alter table public.claves_lectura enable row level security;
create policy "claves_lectura: ver la propia" on public.claves_lectura for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.claves_lectura from anon, authenticated;
grant select (user_id, pista, created_at, ultimo_uso) on public.claves_lectura to authenticated;


-- 1) Sin montos para el administrador ---------------------------------------------------------------
create or replace function public.admin_cuentas()
returns table(user_id uuid, nombre text, correo text, creada timestamptz, ultimo_ingreso timestamptz, movimientos bigint,
              saldo numeric, hoja_pista text, hoja_ultimo_uso timestamptz, es_admin boolean)
language sql stable security definer set search_path to '' as $function$
  select u.id, coalesce(u.raw_user_meta_data->>'nombre', ''), u.email::text, u.created_at, u.last_sign_in_at,
         (select count(*) from public.movimientos m where m.user_id = u.id),
         null::numeric,
         k.pista, k.ultimo_uso,
         exists (select 1 from public.administradores a where a.user_id = u.id)
    from auth.users u left join public.claves_hoja_usuario k on k.user_id = u.id
   order by u.created_at;
$function$;

create or replace function public.cuentas_hoja(p_clave text)
returns table(nombre text, correo text, cuenta_creada text, correo_confirmado text, ultimo_ingreso text, movimientos bigint,
              total_ingresos numeric, total_gastos numeric, saldo numeric, ultimo_movimiento text, atajo_iphone text)
language plpgsql security definer set search_path to '' as $function$
begin
  if not exists (select 1 from public.config_privada c
                  where c.nombre = 'clave_hoja'
                    and c.valor_hash = encode(extensions.digest(coalesce(p_clave, ''), 'sha256'), 'hex')) then
    raise exception 'Clave de la hoja no válida';
  end if;
  return query
  select coalesce(u.raw_user_meta_data->>'nombre', '')::text,
         u.email::text,
         to_char(u.created_at at time zone 'America/Lima', 'DD/MM/YYYY') || ' ' || to_char(u.created_at at time zone 'America/Lima', 'HH24:MI') || ' h',
         case when u.email_confirmed_at is null then 'No' else 'Sí' end,
         coalesce(to_char(u.last_sign_in_at at time zone 'America/Lima', 'DD/MM/YYYY') || ' ' || to_char(u.last_sign_in_at at time zone 'America/Lima', 'HH24:MI') || ' h', 'Nunca'),
         count(m.id),
         null::numeric, null::numeric, null::numeric,
         coalesce('del ' || to_char(max(m.fecha), 'DD/MM/YYYY'), 'Sin movimientos'),
         case when exists (select 1 from public.claves_atajo k where k.user_id = u.id) then 'Sí' else 'No' end
    from auth.users u
    left join public.movimientos m on m.user_id = u.id
   group by u.id
   order by u.created_at;
end; $function$;

create or replace function public.registro_usuarios(p_clave text) returns json
language plpgsql stable security definer set search_path to '' as $function$
begin
  if not public._clave_registro_ok(p_clave) then raise exception 'Clave de la hoja no válida'; end if;
  return (select coalesce(json_agg(x order by x.registro), '[]'::json) from (
    select u.id, coalesce(f.nombre, u.raw_user_meta_data->>'nombre', '') as nombre, f.edad, coalesce(f.telefono, '') as telefono, u.email as correo,
           coalesce(f.usos, '{}') as usos, coalesce(f.origen, '') as origen, coalesce(f.acepta_datos, false) as acepta_datos,
           u.created_at as registro, u.email_confirmed_at is not null as confirmado, u.last_sign_in_at as ultimo_ingreso,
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

-- 2) Ya no se copian movimientos a hojas del administrador -------------------------------------------
create or replace function public.hoja_movimientos(p_clave text, p_user uuid) returns json
language plpgsql stable security definer set search_path to '' as $function$
begin
  raise exception 'Desactivado: por privacidad, cada persona arma su hoja en su propio Google Drive desde Mi perfil.';
end $function$;

-- 3) Lista del Comando de la caja (solo la llama la función web "admin") ------------------------------
create or replace function public.comando_cuentas() returns json
language sql stable security definer set search_path to '' as $function$
  select coalesce(json_agg(x order by x.registro desc), '[]'::json) from (
    select u.id, coalesce(f.nombre, u.raw_user_meta_data->>'nombre', '') as nombre, f.nombres, f.apellidos,
           u.email as correo, coalesce(f.telefono, '') as telefono, f.edad, f.fecha_nacimiento,
           coalesce(f.usos, '{}') as usos, coalesce(f.interes_usos, '{}') as interes, coalesce(f.origen, '') as origen,
           coalesce(f.acepta_datos, false) as acepta_datos,
           u.created_at as registro, u.email_confirmed_at is not null as confirmado, u.last_sign_in_at as ultimo_ingreso,
           (u.banned_until is not null and u.banned_until > now()) as suspendida,
           (select max(m.created_at) from public.movimientos m where m.user_id = u.id) as ultima_actividad,
           exists (select 1 from public.claves_atajo k where k.user_id = u.id) as atajo,
           exists (select 1 from public.claves_lectura k where k.user_id = u.id) as hoja,
           exists (select 1 from public.administradores a where a.user_id = u.id) as admin
      from auth.users u left join public.perfiles f on f.user_id = u.id) x;
$function$;
revoke execute on function public.comando_cuentas() from public, anon, authenticated;

-- 4) Clave de lectura para la hoja personal ----------------------------------------------------------
-- La persona genera (o cambia) su propia clave. Se muestra una sola vez; solo se guarda su huella.
create or replace function public.generar_mi_clave_lectura() returns text
language plpgsql security definer set search_path to '' as $function$
declare v_uid uuid := auth.uid(); v_clave text := 'leer_' || encode(extensions.gen_random_bytes(24), 'hex');
begin
  if v_uid is null then raise exception 'Inicia sesión otra vez.'; end if;
  insert into public.claves_lectura (user_id, clave_hash, pista)
  values (v_uid, encode(extensions.digest(v_clave, 'sha256'), 'hex'), right(v_clave, 4))
  on conflict (user_id) do update set clave_hash = excluded.clave_hash, pista = excluded.pista, created_at = now(), ultimo_uso = null;
  return v_clave;
end $function$;
revoke execute on function public.generar_mi_clave_lectura() from public, anon;
grant execute on function public.generar_mi_clave_lectura() to authenticated;

-- Movimientos de la persona dueña de la clave (solo la llama la función web "mi-hoja")
create or replace function public.mi_hoja(p_clave text) returns json
language plpgsql security definer set search_path to '' as $function$
declare v_uid uuid;
begin
  select user_id into v_uid from public.claves_lectura
   where clave_hash = encode(extensions.digest(coalesce(p_clave, ''), 'sha256'), 'hex');
  if v_uid is null then raise exception 'Clave no válida'; end if;
  update public.claves_lectura set ultimo_uso = now() where user_id = v_uid;
  return (select coalesce(json_agg(x order by x.fecha desc, x.registrado desc), '[]'::json) from (
    select m.fecha, coalesce(m.movimiento, m.tipo) as tipo, coalesce(m.ambito, 'Personal') as ambito, m.categoria, m.subcategoria,
           m.descripcion, m.persona, m.medio, m.monto, m.efecto_caja as efecto, m.origen,
           coalesce(m.registrado_nombre, '') as quien, m.created_at as registrado
      from public.movimientos m where m.user_id = v_uid) x);
end $function$;
revoke execute on function public.mi_hoja(text) from public, anon, authenticated;
