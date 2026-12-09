// Hoja de cálculo personal: devuelve los movimientos de una persona como CSV para su propia hoja de Google
// (=IMPORTDATA). Se autentica con la clave de lectura que la persona genera en "Mi perfil" (empieza con "leer_").
// Solo lee: con esta clave no se puede registrar, cambiar ni borrar nada.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const COLS: [string, string][] = [
  ["fecha", "Fecha"], ["tipo", "Tipo"], ["ambito", "Ámbito"], ["categoria", "Categoría"],
  ["subcategoria", "Subcategoría"], ["descripcion", "Descripción"], ["persona", "Persona"], ["medio", "Medio"],
  ["monto", "Monto (S/)"], ["efecto", "Efecto en caja (S/)"], ["origen", "Origen"], ["quien", "Registrado por"],
];
const celda = (v: unknown) => {
  const s = v === null || v === undefined ? "" : String(v);
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const clave = url.searchParams.get("clave") ?? "";
  if (!/^leer_[0-9a-f]{48}$/.test(clave)) return new Response("Falta tu clave de hoja. Genérala en Caja Personal → Mi perfil.", { status: 401 });
  const r = await fetch(`${URL_BASE}/rest/v1/rpc/mi_hoja`, {
    method: "POST",
    headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p_clave: clave }),
  });
  if (!r.ok) return new Response("Clave no válida. Genera una nueva en Caja Personal → Mi perfil.", { status: 403 });
  const filas: Record<string, unknown>[] = await r.json();
  const csv = [COLS.map(([, t]) => t).join(","), ...filas.map((f) => COLS.map(([k]) => celda(f[k])).join(","))].join("\n");
  return new Response(csv, { headers: { "Content-Type": "text/csv; charset=utf-8", "Cache-Control": "no-store" } });
});
