// Registrar por foto: lee una hoja de registro, cuaderno o recibo y devuelve los movimientos que encuentra.
// No guarda nada: la persona revisa las filas en la web y las guarda ella misma.
// La foto no se almacena; se envía una sola vez a la IA para leerla.
// Necesita el secreto ANTHROPIC_API_KEY en la configuración de funciones de Supabase.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const CLAVE_IA = Deno.env.get("ANTHROPIC_API_KEY") || "";
const MODELO = Deno.env.get("MODELO_FOTO") || "claude-sonnet-5-5";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const HERRAMIENTA = {
  name: "registrar_movimientos",
  description: "Devuelve los movimientos de dinero leídos en la foto.",
  input_schema: {
    type: "object",
    properties: {
      es_registro: { type: "boolean", description: "true si la foto muestra gastos o ingresos anotados (hoja, cuaderno, recibo, boleta)." },
      aviso: { type: "string", description: "Mensaje corto para la persona si algo no se pudo leer o la foto no es un registro. Vacío si todo va bien." },
      movimientos: {
        type: "array",
        items: {
          type: "object",
          properties: {
            fecha: { type: "string", description: "AAAA-MM-DD" },
            tipo: { type: "string", enum: ["Ingreso", "Gasto"] },
            descripcion: { type: "string", description: "Detalle tal como está escrito, corto." },
            categoria: { type: "string", description: "Una de las categorías dadas, o vacío si ninguna encaja." },
            monto: { type: "number", description: "Monto en soles, positivo." },
            confianza: { type: "string", enum: ["alta", "media", "baja"] },
            nota: { type: "string", description: "Qué revisar si la confianza no es alta. Vacío si no hace falta." },
          },
          required: ["fecha", "tipo", "descripcion", "categoria", "monto", "confianza"],
        },
      },
    },
    required: ["es_registro", "movimientos"],
  },
};

function instrucciones(hoy: string, cats: { Ingreso: string[]; Gasto: string[] }) {
  return `Eres el lector de fotos de "Caja Personal", una app peruana para anotar ingresos y gastos en soles (S/).
Hoy es ${hoy}. En la foto hay una hoja de registro, un cuaderno, un recibo o una boleta.

Lee cada línea que sea un gasto o un ingreso y devuélvela como un movimiento:
- tipo: "Ingreso" si es dinero que entra (columna de ingresos, "entró", "cobré", "me pagaron", signo +); "Gasto" si sale (columna de gastos, "pagué", "compré", signo −). Si no hay pista, es Gasto.
- monto: número en soles. "12.50", "12,50" y "S/ 12.5" son 12.5. Si dice dólares o "$", ponlo igual y explícalo en nota con confianza "baja".
- fecha: la de la línea o la del encabezado o bloque al que pertenece. Si solo hay día (por ejemplo "5"), usa el mes y año de hoy; si ese día aún no llega este mes, usa el mes anterior. Nunca una fecha futura. Si no hay ninguna fecha, usa ${hoy}.
- descripcion: el detalle como está escrito, corto y con ortografía corregida.
- categoria: elige la que mejor encaje de estas listas, escrita igual; si ninguna encaja, deja vacío.
  Ingreso: ${cats.Ingreso.join(" | ") || "(sin lista)"}
  Gasto: ${cats.Gasto.join(" | ") || "(sin lista)"}
- confianza: "alta" si se lee claro; "media" si dudas en la categoría o la fecha; "baja" si dudas en el monto o el texto, y di qué revisar en nota.
- No incluyas líneas de TOTAL, SUBTOTAL, SALDO, "suma", ni montos tachados. En un recibo o boleta con varios productos, devuelve un solo gasto por el total pagado, con el nombre del comercio como descripción.
- Si la foto no es un registro de dinero o no se puede leer, devuelve es_registro=false, movimientos vacío y un aviso corto en español.

Responde SOLO llamando a la herramienta registrar_movimientos, sin texto aparte.`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    // Solo personas con sesión iniciada
    const auth = req.headers.get("Authorization") || "";
    const ur = await fetch(`${URL_BASE}/auth/v1/user`, { headers: { apikey: ANON, Authorization: auth } });
    if (!ur.ok) return json({ error: "Inicia sesión otra vez." }, 401);
    if (!CLAVE_IA) return json({ error: "La lectura de fotos todavía no está activada. Escríbele al administrador." }, 503);

    const { imagen, tipo, hoy, categorias } = await req.json();
    if (typeof imagen !== "string" || imagen.length < 1000) return json({ error: "No llegó la foto. Vuelve a elegirla." }, 400);
    if (imagen.length > 7_000_000) return json({ error: "La foto es muy pesada. Prueba con otra." }, 413);
    const media = ["image/jpeg", "image/png", "image/webp"].includes(tipo) ? tipo : "image/jpeg";
    const fecha = /^\d{4}-\d{2}-\d{2}$/.test(hoy || "") ? hoy : new Date().toISOString().slice(0, 10);
    const lista = (x: unknown) => Array.isArray(x) ? x.filter((c) => typeof c === "string").map((c: string) => c.slice(0, 60)).slice(0, 80) : [];
    const cats = { Ingreso: lista(categorias?.Ingreso), Gasto: lista(categorias?.Gasto) };

    const r = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: { "x-api-key": CLAVE_IA, "anthropic-version": "2023-06-01", "content-type": "application/json" },
      body: JSON.stringify({
        model: MODELO,
        max_tokens: 4096,
        tools: [HERRAMIENTA],
        tool_choice: { type: "auto" },
        messages: [{ role: "user", content: [
          { type: "image", source: { type: "base64", media_type: media, data: imagen } },
          { type: "text", text: instrucciones(fecha, cats) },
        ] }],
      }),
    });
    const d = await r.json();
    if (!r.ok) {
      console.error("IA", r.status, JSON.stringify(d).slice(0, 500));
      return json({ error: r.status === 429 || r.status === 529 ? "El lector de fotos está ocupado. Inténtalo en un minuto." : "No se pudo leer la foto. Inténtalo otra vez." }, 502);
    }
    const uso = (d.content || []).find((c: { type: string }) => c.type === "tool_use");
    let res = uso?.input;
    if (!res) {  // por si respondió con texto: busca el JSON dentro
      const txt = (d.content || []).filter((c: { type: string }) => c.type === "text").map((c: { text: string }) => c.text).join("\n");
      const m = txt.match(/\{[\s\S]*\}/);
      try { res = m ? JSON.parse(m[0]) : null; } catch (_) { res = null; }
    }
    res = res || { es_registro: false, movimientos: [] };
    const movimientos = (res.movimientos || [])
      .filter((m: { monto: number }) => typeof m.monto === "number" && m.monto > 0)
      .map((m: Record<string, unknown>) => ({
        fecha: /^\d{4}-\d{2}-\d{2}$/.test(String(m.fecha)) && String(m.fecha) <= fecha ? m.fecha : fecha,
        tipo: m.tipo === "Ingreso" ? "Ingreso" : "Gasto",
        descripcion: String(m.descripcion || "").slice(0, 120),
        categoria: [...cats.Ingreso, ...cats.Gasto].includes(String(m.categoria)) ? m.categoria : "",
        monto: Math.round(Number(m.monto) * 100) / 100,
        confianza: ["alta", "media", "baja"].includes(String(m.confianza)) ? m.confianza : "media",
        nota: String(m.nota || "").slice(0, 160),
      }));
    return json({ movimientos, aviso: res.es_registro === false ? (res.aviso || "No encontré gastos ni ingresos en la foto.") : (res.aviso || "") });
  } catch (e) {
    console.error(e);
    return json({ error: "No se pudo leer la foto. Inténtalo otra vez." }, 500);
  }
});
