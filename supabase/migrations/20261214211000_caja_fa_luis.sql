-- Caja FA de Luis Tueros (14/12/2026)
-- Luis ya tiene su Caja FA: todo lo que se ha llevado de su dinero guardado (48 movimientos, del 10/10 al 07/12/2026)
-- pasa de su caja personal a la Caja FA. No se cambia ningún monto, fecha ni dato; solo la caja a la que pertenecen.
-- Se apagan por un momento los disparadores de cambio para no marcar los 48 como "modificados por la hoja".
do $$
declare v_luis uuid; v_admin uuid; n int;
begin
  select id into v_luis from auth.users where lower(email) = 'ltueros15@gmail.com';
  if v_luis is null then raise exception 'No encontré la cuenta de Luis Tueros'; end if;
  select user_id into v_admin from public.administradores order by user_id limit 1;

  insert into public.cajas_fa (user_id, activa, activada_por) values (v_luis, true, v_admin)
  on conflict (user_id) do update set activa = true, updated_at = now();

  alter table public.movimientos disable trigger marcar_cambio;
  alter table public.movimientos disable trigger completar_movimiento;
  update public.movimientos set caja = 'fa', updated_at = now() where user_id = v_luis and caja = 'personal';
  get diagnostics n = row_count;
  alter table public.movimientos enable trigger marcar_cambio;
  alter table public.movimientos enable trigger completar_movimiento;
  raise notice 'Movimientos de Luis pasados a la Caja FA: %', n;
end $$;
