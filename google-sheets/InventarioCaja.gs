/**
 * INVENTARIO DATOS ↔ CAJA PERSONAL (Ventas · catálogo de Swagg Drip)
 *
 * Cada 5 minutos manda el inventario de la hoja a la plataforma (cg_inventario):
 *   · prenda nueva → se crea en el catálogo con el stock de la hoja
 *   · cambio de datos o precio → se actualiza la ficha
 *   · cambio de stock a mano (Stock histórico) → entra como ajuste "Desde la hoja de inventario"
 *   · prenda eliminada de la hoja → queda inactiva en el catálogo
 * Y trae los ajustes hechos en la plataforma con "Ajustar": los suma a Stock histórico y
 * AJUSTES NETOS y deja una nota en OBSERVACIONES, igual que un ajuste manual en la hoja.
 * Las ventas no pasan por aquí: siguen viajando por MOVIMIENTOS con su "Código producto".
 * Usa la misma clave de hoja que la sincronización de MOVIMIENTOS (cpClave_ / cpApi_).
 * Instalar una vez: ejecutar invcpInstalar().
 */
const INVCP_TAB = 'INVENTARIO DATOS';
const INVCP_NEGOCIO = 'Swagg Drip';

function invcpInstalar() {
  ScriptApp.getProjectTriggers().forEach(t => { if (t.getHandlerFunction() === 'invcpSync') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('invcpSync').timeBased().everyMinutes(5).create();
  return invcpSync();
}

function invcpTitulo_(s) {
  s = String(s === null || s === undefined ? '' : s).trim();
  return s ? s.toLowerCase().replace(/(^|[\s\-\/(.])([a-záéíóúñü])/g, (m, a, b) => a + b.toUpperCase()) : '';
}

function invcpSync() {
  if (typeof cpClave_ !== 'function' || typeof cpApi_ !== 'function') return null;
  const clave = cpClave_(); if (!clave) return null;
  // Candado propio: no toca MOVIMIENTOS, así no espera a la sincronización de la caja (cpTick)
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(10000)) return null;
  try {
    const sh = SpreadsheetApp.getActive().getSheetByName(INVCP_TAB);
    const last = sh.getLastRow(), lastCol = sh.getLastColumn();
    const head = sh.getRange(5, 1, 1, lastCol).getValues()[0].map(x => String(x).trim());
    const c = n => head.indexOf(n);
    const I = { cod: c('CÓDIGO PRODUCTO'), gen: c('GÉNERO'), cat: c('CATEGORÍA'), des: c('PRODUCTO / DESCRIPCIÓN'), mod: c('TIPO / MODELO'),
      talla: c('TALLA'), color: c('COLOR'), cond: c('CONDICIÓN'), marca: c('MARCA'), neg: c('NEGOCIO'), costo: c('COSTO UNITARIO'),
      precio: c('PRECIO BASE'), stock: c('STOCK SEGÚN REGISTRO'), base: c('Stock histórico'), aj: c('AJUSTES NETOS'), obs: c('OBSERVACIONES') };
    const falta = Object.keys(I).filter(k => I[k] < 0);
    if (falta.length) throw new Error('INVENTARIO DATOS: faltan columnas para sincronizar (' + falta.join(', ') + ').');
    const vals = last >= 6 ? sh.getRange(6, 1, last - 5, lastCol).getValues() : [];
    const txt = v => String(v === null || v === undefined ? '' : v).trim();
    const num = v => (v === '' || v === null || v === undefined || isNaN(Number(v))) ? '' : Number(v);
    const prods = [], filaDe = {};
    vals.forEach((r, i) => {
      const cod = txt(r[I.cod]); if (!cod) return;
      const neg = txt(r[I.neg]); if (neg && neg.toLowerCase() !== INVCP_NEGOCIO.toLowerCase()) return;
      filaDe[cod] = 6 + i;
      const p = {
        codigo: cod,
        nombre: invcpTitulo_(txt(r[I.mod]).replace(/\s+[—–-]\s+/g, ' ')) || invcpTitulo_(r[I.cat]) || cod,
        marca: invcpTitulo_(r[I.marca]), genero: txt(r[I.gen]), categoria: txt(r[I.cat]), talla: txt(r[I.talla]),
        color: invcpTitulo_(r[I.color]), condicion: txt(r[I.cond]), precio: num(r[I.precio]), costo: num(r[I.costo]),
        notas: txt(r[I.des]), stock: num(r[I.stock]) === '' ? 0 : num(r[I.stock]), base: num(r[I.base]) === '' ? 0 : num(r[I.base]),
      };
      p.huella = Utilities.base64Encode(Utilities.computeDigest(Utilities.DigestAlgorithm.MD5,
        JSON.stringify([p.nombre, p.marca, p.genero, p.categoria, p.talla, p.color, p.condicion, p.precio, p.costo, p.notas]), Utilities.Charset.UTF_8));
      prods.push(p);
    });
    if (!prods.length) return null;   // hoja vacía o sin leer: no se manda nada
    const res = cpApi_('cg_inventario', { p_clave: clave, p_productos: prods, p_negocio: INVCP_NEGOCIO });

    (res.desde_plataforma || []).forEach(a => {
      const row = filaDe[a.codigo], cant = Number(a.cantidad) || 0;
      if (!row || !cant) return;
      const ac = sh.getRange(row, I.base + 1), o = sh.getRange(row, I.aj + 1), t = sh.getRange(row, I.obs + 1);
      if (!ac.getFormula()) ac.setValue((Number(ac.getValue()) || 0) + cant);
      o.setValue((Number(o.getValue()) || 0) + cant);
      const nota = 'Ajuste en Caja Personal ' + a.fecha + ' (' + (a.motivo || 'Ajuste') + (a.nota ? ': ' + a.nota : '') + '): ' + (cant > 0 ? '+' : '') + cant + '.';
      t.setValue(t.getValue() ? t.getValue() + ' · ' + nota : nota);
    });
    if (res.aviso) SpreadsheetApp.getActive().toast(res.aviso, 'Caja Personal · inventario', 10);
    PropertiesService.getDocumentProperties().setProperty('INVCP_ULTIMA', JSON.stringify({ cuando: new Date().toISOString(),
      nuevos: res.nuevos, actualizados: res.actualizados, ajustes: res.ajustes, bajas: res.bajas, traidos: (res.desde_plataforma || []).length, aviso: res.aviso }));
    return res;
  } finally { lock.releaseLock(); }
}

function invcpDiag() {
  Logger.log('clave: ' + (typeof cpClave_ === 'function' ? !!cpClave_() : 'sin cpClave_') + ' · cpApi_: ' + typeof cpApi_);
  Logger.log(JSON.stringify(invcpSync()));
}
