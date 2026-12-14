-- Caja FA (piloto, 14/12/2026)
-- Una caja donde otra persona (el administrador) guarda el dinero de la cuenta y hace los movimientos:
-- depósitos que recibe, Yapes y pagos a terceros, efectivo y transferencias que le devuelve, compras.
-- La persona dueña de la cuenta solo ve esos movimientos (sección "Caja FA" en la web); no los registra,
-- no los cambia ni los borra. Solo el administrador activa la Caja FA en una cuenta, desde el Comando.
-- Ninguna cuenta nueva la trae.

-- 1) A qué caja pertenece cada movimiento ------------------------------------------------------------
alter table public.movimientos add column if not exists caja text not null default 'personal';
do $$ begin
  alter table public.movimientos add constraint movimientos_caja_check check (caja in ('personal', 'fa'));
exception when duplicate_object then null; end $$;
create index if not exists movimientos_user_caja_idx on public.movimientos (user_id, caja);

-- 2) Cuentas con Caja FA -----------------------------------------------------------------------------
create table if not exists public.cajas_fa (
  user_id uuid primary key references auth.users(id) on delete cascade,
  activa boolean not null default true,
  activada_por uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.cajas_fa enable row level security;
drop policy if exists "cajas_fa: ver la propia" on public.cajas_fa;
create policy "cajas_fa: ver la propia" on public.cajas_fa for select to authenticated
  using ((select auth.uid()) = user_id or public.puede_ver(user_id));
revoke all on public.cajas_fa from anon, authenticated;
grant select on public.cajas_fa to authenticated;

-- 3) La persona solo escribe en su caja personal -----------------------------------------------------
drop policy if exists "movimientos: crear propios" on public.movimientos;
create policy "movimientos: crear propios" on public.movimientos for insert to authenticated
  with check ((select auth.uid()) = user_id and caja = 'personal');
drop policy if exists "movimientos: editar propios" on public.movimientos;
create policy "movimientos: editar propios" on public.movimientos for update to authenticated
  using ((select auth.uid()) = user_id and caja = 'personal')
  with check ((select auth.uid()) = user_id and caja = 'personal');
drop policy if exists "movimientos: borrar propios" on public.movimientos;
create policy "movimientos: borrar propios" on public.movimientos for delete to authenticated
  using ((select auth.uid()) = user_id and caja = 'personal');
drop policy if exists "movimientos: registrar en compartidos" on public.movimientos;
create policy "movimientos: registrar en compartidos" on public.movimientos for insert to authenticated
  with check (public.puede_registrar(user_id) and caja = 'personal');
drop policy if exists "movimientos: borrar lo que registré en compartidos" on public.movimientos;
create policy "movimientos: borrar lo que registré en compartidos" on public.movimientos for delete to authenticated
  using (public.puede_registrar(user_id) and registrado_por = (select auth.uid()) and caja = 'personal');

-- 4) Funciones del administrador (las llama el Comando con la sesión del administrador) ---------------
create or replace function public._solo_admin() returns void
language plpgsql stable security definer set search_path to '' as $function$
begin
  if not public.es_admin() then raise exception 'Solo el administrador maneja la Caja FA.'; end if;
end $function$;
revoke execute on function public._solo_admin() from public, anon, authenticated;

-- Activar o quitar la Caja FA de una cuenta. Quitarla no borra nada: sus movimientos quedan guardados.
create or replace function public.caja_fa_activar(p_user uuid, p_activa boolean) returns json
language plpgsql security definer set search_path to '' as $function$
begin
  perform public._solo_admin();
  if not exists (select 1 from auth.users where id = p_user) then raise exception 'No encontré esa cuenta.'; end if;
  insert into public.cajas_fa as c (user_id, activa, activada_por)
  values (p_user, coalesce(p_activa, false), auth.uid())
  on conflict (user_id) do update set activa = coalesce(p_activa, false), activada_por = auth.uid(), updated_at = now();
  return json_build_object('ok', true, 'activa', coalesce(p_activa, false));
end $function$;

-- Movimientos de la Caja FA de una cuenta (nunca los de su caja personal).
create or replace function public.caja_fa_movimientos(p_user uuid) returns json
language plpgsql stable security definer set search_path to '' as $function$
begin
  perform public._solo_admin();
  return json_build_object(
    'activa', coalesce((select activa from public.cajas_fa where user_id = p_user), false),
    'movimientos', (select coalesce(json_agg(x order by x.fecha desc, x.created_at desc), '[]'::json) from (
      select m.id, m.fecha, m.tipo, m.categoria, m.subcategoria, m.descripcion, m.persona, m.medio, m.monto,
             m.registrado_nombre, m.modificado_nombre, m.created_at, m.updated_at
        from public.movimientos m where m.user_id = p_user and m.caja = 'fa') x));
end $function$;

-- Registrar (p_id nulo) o corregir un movimiento de la Caja FA.
create or replace function public.caja_fa_guardar(p_user uuid, p_id uuid, p_fecha date, p_tipo text, p_categoria text,
  p_descripcion text default null, p_persona text default null, p_medio text default null, p_monto numeric default null)
returns json language plpgsql security definer set search_path to '' as $function$
declare v_id uuid; v_cat text := nullif(btrim(coalesce(p_categoria, '')), '');
begin
  perform public._solo_admin();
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

-- Eliminar un movimiento de la Caja FA (queda copia en movimientos_eliminados).
create or replace function public.caja_fa_eliminar(p_user uuid, p_id uuid) returns json
language plpgsql security definer set search_path to '' as $function$
declare v_id uuid;
begin
  perform public._solo_admin();
  delete from public.movimientos where id = p_id and user_id = p_user and caja = 'fa' returning id into v_id;
  if v_id is null then raise exception 'Ese movimiento ya no está en la Caja FA.'; end if;
  return json_build_object('ok', true);
end $function$;

revoke execute on function public.caja_fa_activar(uuid, boolean) from public, anon;
revoke execute on function public.caja_fa_movimientos(uuid) from public, anon;
revoke execute on function public.caja_fa_guardar(uuid, uuid, date, text, text, text, text, text, numeric) from public, anon;
revoke execute on function public.caja_fa_eliminar(uuid, uuid) from public, anon;
grant execute on function public.caja_fa_activar(uuid, boolean) to authenticated;
grant execute on function public.caja_fa_movimientos(uuid) to authenticated;
grant execute on function public.caja_fa_guardar(uuid, uuid, date, text, text, text, text, text, numeric) to authenticated;
grant execute on function public.caja_fa_eliminar(uuid, uuid) to authenticated;

-- 5) El Comando sabe qué cuentas tienen Caja FA (sin montos) -------------------------------------------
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
           exists (select 1 from public.cajas_fa c where c.user_id = u.id and c.activa) as caja_fa
      from auth.users u left join public.perfiles f on f.user_id = u.id) x;
$function$;
revoke execute on function public.comando_cuentas() from public, anon, authenticated;

-- 6) El pulso de la web también se entera cuando se activa o quita la Caja FA ---------------------------
create or replace function public.estado_cuenta(p_user uuid default null) returns json
language plpgsql stable security definer set search_path to '' as $function$
declare v uuid := coalesce(p_user, auth.uid());
begin
  if auth.uid() is null or v is null or not coalesce(v = auth.uid() or public.puede_ver(v), false) then
    raise exception 'Sin acceso a esta cuenta';
  end if;
  return json_build_object(
    'movimientos', (select count(*) from public.movimientos where user_id = v),
    'cambio', (select max(updated_at) from public.movimientos where user_id = v),
    'eliminado', (select max(eliminado_at) from public.movimientos_eliminados where user_id = v),
    'config', (select updated_at from public.cuenta_config where user_id = v),
    'caja_fa', (select updated_at from public.cajas_fa where user_id = v),
    'hoja_clave', exists (select 1 from public.claves_hoja_usuario where user_id = v),
    'hoja_visto', (select ultimo_uso from public.claves_hoja_usuario where user_id = v),
    'ahora', now());
end; $function$;
