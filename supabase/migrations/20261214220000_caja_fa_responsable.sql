-- Caja FA: quién la maneja (14/12/2026)
-- Cada Caja FA puede tener una cuenta responsable: la persona que guarda el dinero. Esa cuenta ve en su
-- plataforma la sección "Cajas FA" con las cajas que maneja y puede registrar, corregir y eliminar sus
-- movimientos, sin ser administradora y sin ver nada de la caja personal de la otra persona.
-- El administrador también las maneja todas y elige el responsable desde el Comando.

alter table public.cajas_fa add column if not exists responsable_id uuid references auth.users(id) on delete set null;

-- ¿Quien llama puede manejar la Caja FA de esta cuenta?
create or replace function public._maneja_fa(p_user uuid) returns boolean
language sql stable security definer set search_path to '' as $function$
  select public.es_admin()
      or exists (select 1 from public.cajas_fa c where c.user_id = p_user and c.activa and c.responsable_id = auth.uid());
$function$;
revoke execute on function public._maneja_fa(uuid) from public, anon, authenticated;

-- Las Cajas FA que maneja quien llama (el administrador ve todas las activas), con su saldo.
create or replace function public.mis_cajas_fa() returns json
language sql stable security definer set search_path to '' as $function$
  select coalesce(json_agg(x order by x.nombre), '[]'::json) from (
    select c.user_id as id,
           coalesce(nullif(f.nombre, ''), u.raw_user_meta_data->>'nombre', u.email) as nombre,
           (select coalesce(sum(case when m.tipo = 'Ingreso' then m.monto else -m.monto end), 0)
              from public.movimientos m where m.user_id = c.user_id and m.caja = 'fa') as saldo,
           (select count(*) from public.movimientos m where m.user_id = c.user_id and m.caja = 'fa') as movimientos
      from public.cajas_fa c
      join auth.users u on u.id = c.user_id
      left join public.perfiles f on f.user_id = c.user_id
     where c.activa and (public.es_admin() or c.responsable_id = auth.uid())) x;
$function$;
revoke execute on function public.mis_cajas_fa() from public, anon;
grant execute on function public.mis_cajas_fa() to authenticated;

-- El administrador elige quién maneja la Caja FA de una cuenta (por correo; vacío = solo el administrador).
create or replace function public.caja_fa_responsable(p_user uuid, p_correo text) returns json
language plpgsql security definer set search_path to '' as $function$
declare v_resp uuid;
begin
  perform public._solo_admin();
  if not exists (select 1 from public.cajas_fa where user_id = p_user) then raise exception 'Esta cuenta no tiene Caja FA.'; end if;
  if nullif(btrim(coalesce(p_correo, '')), '') is not null then
    select id into v_resp from auth.users where lower(email) = lower(btrim(p_correo));
    if v_resp is null then raise exception 'No hay ninguna cuenta con ese correo.'; end if;
    if v_resp = p_user then raise exception 'La persona no puede manejar su propia Caja FA.'; end if;
  end if;
  update public.cajas_fa set responsable_id = v_resp, updated_at = now() where user_id = p_user;
  return json_build_object('ok', true, 'correo', (select email from auth.users where id = v_resp));
end $function$;
revoke execute on function public.caja_fa_responsable(uuid, text) from public, anon;
grant execute on function public.caja_fa_responsable(uuid, text) to authenticated;

-- Las funciones de movimientos aceptan al administrador o al responsable de esa caja.
create or replace function public.caja_fa_movimientos(p_user uuid) returns json
language plpgsql stable security definer set search_path to '' as $function$
begin
  if not public._maneja_fa(p_user) then raise exception 'No manejas esta Caja FA.'; end if;
  return json_build_object(
    'activa', coalesce((select activa from public.cajas_fa where user_id = p_user), false),
    'movimientos', (select coalesce(json_agg(x order by x.fecha desc, x.created_at desc), '[]'::json) from (
      select m.id, m.fecha, m.tipo, m.categoria, m.subcategoria, m.descripcion, m.persona, m.medio, m.monto,
             m.registrado_nombre, m.modificado_nombre, m.created_at, m.updated_at
        from public.movimientos m where m.user_id = p_user and m.caja = 'fa') x));
end $function$;

create or replace function public.caja_fa_guardar(p_user uuid, p_id uuid, p_fecha date, p_tipo text, p_categoria text,
  p_descripcion text default null, p_persona text default null, p_medio text default null, p_monto numeric default null)
returns json language plpgsql security definer set search_path to '' as $function$
declare v_id uuid; v_cat text := nullif(btrim(coalesce(p_categoria, '')), '');
begin
  if not public._maneja_fa(p_user) then raise exception 'No manejas esta Caja FA.'; end if;
  if not exists (select 1 from public.cajas_fa where user_id = p_user and activa) then
    raise exception 'Esta cuenta no tiene la Caja FA activa.';
  end if;
  if p_tipo not in ('Ingreso', 'Gasto') then raise exception 'Elige si entró o salió dinero.'; end if;
  if p_monto is null or p_monto <= 0 or p_monto >= 10000000 then raise exception 'Escribe un monto mayor que cero.'; end if;
  if p_fecha is null or p_fecha > (now() at time zone 'America/Lima')::date + 1 or p_fecha < date '2000-01-01' then
    raise exception 'Revisa la fecha.';
  end if;
  if v_cat is null or length(v_cat) > 60 then raise exception 'Escribe la categoría (hasta 60 letras).'; end if;
  if length(coalesce(p_descripcion, '')) > 200 or length(coalesce(p_persona, '')) > 80 or length(coalesce(p_medio, '')) > 40 then
    raise exception 'El texto es demasiado largo.';
  end if;
  if p_id is null then
    insert into public.movimientos (user_id, fecha, tipo, categoria, descripcion, persona, medio, monto, origen, caja)
    values (p_user, p_fecha, p_tipo, v_cat, nullif(btrim(coalesce(p_descripcion, '')), ''), nullif(btrim(coalesce(p_persona, '')), ''),
            nullif(btrim(coalesce(p_medio, '')), ''), round(p_monto, 2), 'web', 'fa')
    returning id into v_id;
  else
    update public.movimientos set fecha = p_fecha, tipo = p_tipo,
           movimiento = case when movimiento is null then null else p_tipo end,
           categoria = v_cat, descripcion = nullif(btrim(coalesce(p_descripcion, '')), ''),
           persona = nullif(btrim(coalesce(p_persona, '')), ''), medio = nullif(btrim(coalesce(p_medio, '')), ''),
           monto = round(p_monto, 2)
     where id = p_id and user_id = p_user and caja = 'fa'
    returning id into v_id;
    if v_id is null then raise exception 'Ese movimiento ya no está en la Caja FA.'; end if;
  end if;
  return json_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.caja_fa_eliminar(p_user uuid, p_id uuid) returns json
language plpgsql security definer set search_path to '' as $function$
declare v_id uuid;
begin
  if not public._maneja_fa(p_user) then raise exception 'No manejas esta Caja FA.'; end if;
  delete from public.movimientos where id = p_id and user_id = p_user and caja = 'fa' returning id into v_id;
  if v_id is null then raise exception 'Ese movimiento ya no está en la Caja FA.'; end if;
  return json_build_object('ok', true);
end $function$;

-- El Comando muestra quién maneja cada Caja FA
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
           exists (select 1 from public.administradores a where a.user_id = u.id) as admin,
           exists (select 1 from public.cajas_fa c where c.user_id = u.id and c.activa) as caja_fa,
           (select r.email from public.cajas_fa c join auth.users r on r.id = c.responsable_id where c.user_id = u.id) as caja_fa_responsable
      from auth.users u left join public.perfiles f on f.user_id = u.id) x;
$function$;
revoke execute on function public.comando_cuentas() from public, anon, authenticated;

-- La Caja FA de Luis Tueros la maneja la cuenta fabriciotj15@hotmail.com
update public.cajas_fa set responsable_id = (select id from auth.users where lower(email) = 'fabriciotj15@hotmail.com'), updated_at = now()
 where user_id = (select id from auth.users where lower(email) = 'ltueros15@gmail.com');
