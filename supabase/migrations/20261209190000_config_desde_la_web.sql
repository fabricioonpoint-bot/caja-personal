-- Pagos fijos y presupuesto editables desde la web (09/12/2026)
-- Hasta ahora cuenta_config solo la llenaba la hoja de control general (cg_config).
-- guardar_mi_config deja que la persona dueña de la cuenta los cambie desde la plataforma.
-- Si su hoja de control general está conectada, la próxima vez que cambie PRESUPUESTO o PAGOS FIJOS
-- en la hoja, la hoja vuelve a mandar su versión.

create or replace function public.guardar_mi_config(p_presupuesto jsonb default null, p_fijos jsonb default null)
returns json language plpgsql security definer set search_path to '' as $function$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Inicia sesión otra vez.'; end if;
  if p_presupuesto is not null and (jsonb_typeof(p_presupuesto) <> 'object' or length(p_presupuesto::text) > 100000) then
    raise exception 'Presupuesto no válido';
  end if;
  if p_fijos is not null and (jsonb_typeof(p_fijos) <> 'array' or jsonb_array_length(p_fijos) > 60 or length(p_fijos::text) > 50000) then
    raise exception 'Pagos fijos no válidos';
  end if;
  insert into public.cuenta_config as c (user_id, presupuesto, fijos, updated_at)
  values (v_uid, coalesce(p_presupuesto, '{}'::jsonb), coalesce(p_fijos, '[]'::jsonb), now())
  on conflict (user_id) do update set
    presupuesto = coalesce(p_presupuesto, c.presupuesto),
    fijos = coalesce(p_fijos, c.fijos),
    updated_at = now();
  return json_build_object('ok', true);
end $function$;
revoke execute on function public.guardar_mi_config(jsonb, jsonb) from public, anon;
grant execute on function public.guardar_mi_config(jsonb, jsonb) to authenticated;
