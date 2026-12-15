-- Ventas · Ropa: negocios, catálogo con stock, ferias y ventas con su detalle.
-- Cada venta guarda sus prendas (items) y los movimientos de caja que generó.
-- El stock de cada producto = stock_inicial (al momento del corte)
--   + ajustes (compras, devoluciones, correcciones)
--   − prendas vendidas desde la app (ventas no importadas)
--   − ventas que lleguen de la hoja con su "Código producto" después del corte.

create table if not exists public.ventas_negocios (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  nombre text not null,
  rubro text not null default 'ropa',
  created_at timestamptz not null default now()
);

create table if not exists public.ventas_productos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  negocio_id uuid not null references public.ventas_negocios(id) on delete cascade,
  tipo text not null default 'prenda' check (tipo in ('prenda','lote')),
  codigo text,
  nombre text not null,
  marca text, genero text, categoria text, talla text, color text, condicion text,
  precio numeric(12,2), costo numeric(12,2),
  stock_inicial numeric(12,2) not null default 0,
  corte timestamptz not null default now(),
  notas text,
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.ventas_ajustes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  producto_id uuid not null references public.ventas_productos(id) on delete cascade,
  fecha date not null default current_date,
  cantidad numeric(12,2) not null,
  motivo text not null default 'Ajuste',
  nota text,
  created_at timestamptz not null default now()
);

create table if not exists public.ventas_ferias (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  negocio_id uuid not null references public.ventas_negocios(id) on delete cascade,
  nombre text not null,
  fecha date not null default current_date,
  lugar text,
  estado text not null default 'Abierta' check (estado in ('Abierta','Cerrada')),
  llevo jsonb not null default '[]'::jsonb,
  gastos jsonb not null default '[]'::jsonb,
  notas text,
  movimiento_ids uuid[] not null default '{}',
  created_at timestamptz not null default now()
);

create table if not exists public.ventas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  negocio_id uuid not null references public.ventas_negocios(id) on delete cascade,
  fecha date not null default current_date,
  canal text not null default 'Venta directa',
  feria_id uuid references public.ventas_ferias(id) on delete cascade,
  cliente text, medio text, cuenta text,
  items jsonb not null default '[]'::jsonb,
  total numeric(12,2) not null default 0,
  costo numeric(12,2) not null default 0,
  nota text,
  importada boolean not null default false,
  movimiento_ids uuid[] not null default '{}',
  registrado_nombre text,
  created_at timestamptz not null default now()
);

create index if not exists ventas_negocios_user on public.ventas_negocios(user_id);
create index if not exists ventas_productos_user on public.ventas_productos(user_id, negocio_id);
create index if not exists ventas_productos_neg on public.ventas_productos(negocio_id);
create index if not exists ventas_ajustes_prod on public.ventas_ajustes(producto_id);
create index if not exists ventas_ajustes_user on public.ventas_ajustes(user_id);
create index if not exists ventas_ferias_user on public.ventas_ferias(user_id, fecha desc);
create index if not exists ventas_ferias_neg on public.ventas_ferias(negocio_id);
create index if not exists ventas_user on public.ventas(user_id, fecha desc);
create index if not exists ventas_neg on public.ventas(negocio_id);
create index if not exists ventas_feria on public.ventas(feria_id);

do $$
declare t text;
begin
  foreach t in array array['ventas_negocios','ventas_productos','ventas_ajustes','ventas_ferias','ventas'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "%1$s: ver" on public.%1$I', t);
    execute format('drop policy if exists "%1$s: crear" on public.%1$I', t);
    execute format('drop policy if exists "%1$s: editar" on public.%1$I', t);
    execute format('drop policy if exists "%1$s: borrar" on public.%1$I', t);
    execute format('create policy "%1$s: ver" on public.%1$I for select to authenticated using ((select auth.uid()) = user_id or public.puede_ver(user_id))', t);
    execute format('create policy "%1$s: crear" on public.%1$I for insert to authenticated with check ((select auth.uid()) = user_id or public.puede_registrar(user_id))', t);
    execute format('create policy "%1$s: editar" on public.%1$I for update to authenticated using ((select auth.uid()) = user_id or public.puede_registrar(user_id)) with check ((select auth.uid()) = user_id or public.puede_registrar(user_id))', t);
    execute format('create policy "%1$s: borrar" on public.%1$I for delete to authenticated using ((select auth.uid()) = user_id or public.puede_registrar(user_id))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;
