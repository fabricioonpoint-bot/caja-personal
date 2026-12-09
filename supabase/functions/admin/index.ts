// Comando de la caja: lo que el administrador puede hacer con las cuentas.
// Privacidad: nunca devuelve montos ni movimientos, nunca fija ni ve contraseñas ajenas
// y no genera claves de hoja para otras personas.
// Solo responde a usuarios que están en public.administradores.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const APP_URL = "https://fabricioonpoint-bot.github.io/caja-personal/";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const svc = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" };
const USOS = ["taxista", "obra", "vendedor"];

async function rpc(fn: string, body: unknown) {
  const r = await fetch(`${URL_BASE}/rest/v1/rpc/${fn}`, { method: "POST", headers: svc, body: JSON.stringify(body) });
  const d = await r.json();
  if (!r.ok) throw new Error(d.message || "Error de base de datos");
  return d;
}
const correoOk = (c: string) => typeof c === "string" && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(c);
const uuidOk = (u: unknown) => typeof u === "string" && /^[0-9a-f-]{36}$/i.test(u);

// Envía a la persona el correo para que ella misma elija su contraseña.
async function enviarEnlace(correo: string) {
  const r = await fetch(`${URL_BASE}/auth/v1/recover?redirect_to=${encodeURIComponent(APP_URL)}`, {
    method: "POST", headers: svc, body: JSON.stringify({ email: correo }),
  });
  if (!r.ok) {
    const d = await r.json().catch(() => ({}));
    const m = String(d.msg || d.message || "");
    throw new Error(/rate|seconds/i.test(m) ? "Ya se envió un correo hace poco. Espera un minuto e inténtalo otra vez." : "No se pudo enviar el correo.");
  }
}
async function usuario(id: string) {
  const r = await fetch(`${URL_BASE}/auth/v1/admin/users/${encodeURIComponent(id)}`, { headers: svc });
  if (!r.ok) throw new Error("No encontré esa cuenta.");
  return await r.json();
}
async function esAdmin(id: string) {
  const r = await fetch(`${URL_BASE}/rest/v1/administradores?user_id=eq.${id}&select=user_id`, { headers: svc });
  return r.ok && (await r.json()).length > 0;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    // ¿Quién llama?
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const ur = await fetch(`${URL_BASE}/auth/v1/user`, { headers: { apikey: SERVICE, Authorization: `Bearer ${jwt}` } });
    if (!ur.ok) return json({ error: "Inicia sesión otra vez." }, 401);
    const yo = await ur.json();
    if (!(await esAdmin(yo.id))) return json({ error: "Solo el administrador puede entrar al Comando de la caja." }, 403);

    const { accion, ...p } = await req.json();

    // Lista de cuentas: datos de la cuenta, plan, estado y actividad. Sin montos.
    if (accion === "listar") return json({ cuentas: await rpc("comando_cuentas", {}), yo: yo.id });

    // Crear una cuenta: la persona recibe un correo y elige su propia contraseña.
    if (accion === "crear") {
      const nombres = String(p.nombres || "").trim().replace(/\s+/g, " ").slice(0, 60);
      const apellidos = String(p.apellidos || "").trim().replace(/\s+/g, " ").slice(0, 60);
      const correo = String(p.correo || "").trim().toLowerCase();
      const telefono = String(p.telefono || "").trim().slice(0, 30);
      const usos = Array.isArray(p.usos) ? p.usos.filter((u: string) => USOS.includes(u)) : [];
      if (nombres.length < 2) return json({ error: "Escribe sus nombres." }, 400);
      if (!correoOk(correo)) return json({ error: "Escribe un correo válido." }, 400);
      const temporal = crypto.randomUUID() + crypto.randomUUID();  // nadie la conoce; la persona pone la suya
      const r = await fetch(`${URL_BASE}/auth/v1/admin/users`, {
        method: "POST", headers: svc,
        body: JSON.stringify({ email: correo, password: temporal, email_confirm: true,
          user_metadata: { nombre: `${nombres} ${apellidos}`.trim(), nombres, apellidos, telefono, usos } }),
      });
      const d = await r.json();
      if (!r.ok) {
        const m = String(d.msg || d.message || d.error_description || "");
        if (/already|registered|exists/i.test(m)) return json({ error: "Ese correo ya tiene una cuenta." }, 400);
        return json({ error: m || "No se pudo crear la cuenta." }, 400);
      }
      let enviado = true;
      try { await enviarEnlace(correo); } catch (_) { enviado = false; }
      return json({ user_id: d.id, correo, enviado });
    }

    // Enviar a la persona el correo para que cambie su contraseña (el administrador nunca la ve).
    if (accion === "enlace_password") {
      if (!uuidOk(p.user_id)) return json({ error: "Cuenta no válida." }, 400);
      const u = await usuario(p.user_id);
      await enviarEnlace(u.email);
      return json({ ok: true, correo: u.email });
    }

    // Suspender o reactivar una cuenta. No se puede suspender a un administrador.
    if (accion === "suspender") {
      if (!uuidOk(p.user_id)) return json({ error: "Cuenta no válida." }, 400);
      if (p.user_id === yo.id || (await esAdmin(p.user_id))) return json({ error: "No puedes suspender una cuenta de administrador." }, 400);
      const r = await fetch(`${URL_BASE}/auth/v1/admin/users/${encodeURIComponent(p.user_id)}`, {
        method: "PUT", headers: svc, body: JSON.stringify({ ban_duration: p.suspender ? "876000h" : "none" }),
      });
      if (!r.ok) return json({ error: "No se pudo cambiar el estado de la cuenta." }, 400);
      return json({ ok: true });
    }

    // Activar o quitar un plan de trabajo en la cuenta (sus movimientos y categorías nunca se borran).
    if (accion === "plan") {
      if (!uuidOk(p.user_id) || !USOS.includes(p.plan)) return json({ error: "Plan no válido." }, 400);
      if (p.activar) await rpc("_copiar_plantilla", { p_uid: p.user_id, p_plantilla: p.plan });
      else {
        const r = await fetch(`${URL_BASE}/rest/v1/plantillas_usuario?user_id=eq.${p.user_id}&plantilla=eq.${p.plan}`, {
          method: "PATCH", headers: svc, body: JSON.stringify({ activa: false }),
        });
        if (!r.ok) return json({ error: "No se pudo quitar el plan." }, 400);
      }
      return json({ ok: true });
    }

    // Clave de hoja (control general en doble vía): solo para la propia cuenta del administrador.
    if (accion === "clave_hoja") return json({ clave: await rpc("generar_clave_hoja_usuario", { p_user: yo.id }) });

    return json({ error: "Acción desconocida" }, 400);
  } catch (e) {
    return json({ error: (e as Error).message }, 500);
  }
});
