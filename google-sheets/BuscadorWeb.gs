/**
 * BUSCADOR INVENTARIO con el mismo orden que la web (vista tabla) · 15/12/2026
 *   A #  · B Prenda ✎ · C Stock ✎ · D Vendidos · E Marca ✎ · F Categoría ✎ · G Talla ✎ · H Color ✎
 *   I Género ✎ · J Condición ✎ · K Precio venta ✎ · L Costo ✎ · M Ganancia S/ · N Margen % · O Valor stock
 *   P Código · Q Descripción ✎ · R Ref (oculta; la usan ✕ Eliminar y Foto)
 * Las ediciones las aplica inventarioAlEditarInner_ (Precios.gs) con este mismo mapa de columnas.
 * Ejecutar una vez: acomodarBuscadorComoWeb(). Para volver al diseño anterior: volverBuscadorAnterior().
 */
const BW_HEAD_ = ['#', 'Prenda', 'Stock ✎', 'Vendidos', 'Marca', 'Categoría', 'Talla', 'Color', 'Género', 'Condición',
  'Precio venta ✎', 'Costo ✎', 'Ganancia S/', 'Margen %', 'Valor stock', 'Código', 'Descripción', 'Ref'];

function bwFormula_() {
  return '=ARRAYFORMULA(LET(d,\'INVENTARIO DATOS\'!A6:AL597,' +
    'cod,INDEX(d,,1),gen,INDEX(d,,3),cat,INDEX(d,,4),des,INDEX(d,,5),modl,INDEX(d,,6),tal,INDEX(d,,7),col,INDEX(d,,8),' +
    'con,INDEX(d,,9),mar,INDEX(d,,10),cos,INDEX(d,,12),pre,INDEX(d,,13),vend,INDEX(d,,16),stk,INDEX(d,,17),alta,INDEX(d,,19),ref,INDEX(d,,30),' +
    'sn,IFERROR(stk*1,0),cn,IFERROR(cos*1,0),pn,IFERROR(pre*1,0),vn,IFERROR(vend*1,0),' +
    'txt,LOWER(cod&" "&modl&" "&des&" "&mar&" "&cat&" "&gen&" "&tal&" "&col&" "&con&" "&ref),' +
    'q,LOWER(TRIM($A$4)),sp,SPLIT(q&" ."," "),nw,COLUMNS(sp)-1,' +
    'w,LAMBDA(i,IF(i>nw,TRUE,ISNUMBER(SEARCH(INDEX(sp,1,MIN(i,COLUMNS(sp))),txt)))),' +
    'okq,w(1)*w(2)*w(3)*w(4)*w(5),' +
    'okc,IF(OR($F$4="",$F$4="Todas"),TRUE,cat=$F$4),' +
    'okg,IF(OR($H$4="",$H$4="Todos"),TRUE,gen=$H$4),' +
    'oks,IF($J$4="Con stock",sn>0,IF($J$4="Sin stock",sn<=0,IF($J$4="Sin precio de venta",(pn=0)*(sn>0),IF($J$4="Sin costo",(cn=0)*(sn>0),TRUE)))),' +
    'ok,(cod<>"")*okq*okc*okg*oks,' +
    'mg,IF((pn>0)*(cn>0),pn-cn,""),mp,IF((pn>0)*(cn>0),(pn-cn)/pn,""),val,IF((pn>0)*(sn>0),pn*sn,""),' +
    'res,FILTER(HSTACK(modl,stk,vn,mar,cat,tal,col,gen,con,pre,cos,mg,mp,val,cod,des,ref,alta),ok),' +
    'o,$L$4,' +
    'srt,IF(o="Categoría",SORT(res,5,TRUE,1,TRUE),IF(o="Más stock",SORT(res,2,FALSE),IF(o="Más vendidos",SORT(res,3,FALSE),' +
    'IF(o="Precio más alto",SORT(res,10,FALSE),IF(o="Mayor margen",SORT(res,12,FALSE),IF(o="Más reciente",SORT(res,18,FALSE),SORT(res,1,TRUE,4,TRUE))))))),' +
    'IFERROR(HSTACK(SEQUENCE(ROWS(srt)),CHOOSECOLS(srt,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17)),"Sin resultados con esos filtros")))';
}

/** Pone una fórmula probando primero comas y, si la hoja usa punto y coma, la adapta. */
function bwPonerFormula_(rg, f) {
  try { rg.setFormula(f); SpreadsheetApp.flush(); if (!/^#(ERROR|NAME|N\/A)/.test(String(rg.getDisplayValue()))) return true; } catch (e) {}
  rg.setFormula(f.replace(/,/g, ';'));
  SpreadsheetApp.flush();
  return false;
}

function acomodarBuscadorComoWeb() {
  const ss = SpreadsheetApp.getActive(), inv = ss.getSheetByName('INVENTARIO');
  const props = PropertiesService.getDocumentProperties();
  if (!props.getProperty('BW_A9_ANTERIOR')) {
    props.setProperty('BW_A9_ANTERIOR', inv.getRange('A9').getFormula());
    props.setProperty('BW_HEAD_ANTERIOR', JSON.stringify(inv.getRange(8, 1, 1, 18).getValues()[0]));
  }
  const coma = bwPonerFormula_(inv.getRange('A9'), bwFormula_());
  const fx = f => coma ? f : f.replace(/,/g, ';');
  props.setProperty('F_INV_A9', inv.getRange('A9').getFormula());   // ancla: si alguien escribe encima, vuelve esta
  inv.getRange(8, 1, 1, 18).setValues([BW_HEAD_]);

  const n = inv.getMaxRows() - 8, R = c => inv.getRange(9, c, n, 1);
  inv.getRange(9, 1, n, 17).setBackground(null).setFontWeight('normal').setFontColor(null);
  R(1).setNumberFormat('0').setHorizontalAlignment('center').setFontColor('#8A8578');
  R(2).setFontWeight('bold');
  [3, 4].forEach(c => R(c).setNumberFormat('0').setHorizontalAlignment('center'));
  [11, 12, 13, 15].forEach(c => R(c).setNumberFormat('"S/ "#,##0.00'));
  R(14).setNumberFormat('0%').setHorizontalAlignment('center');
  [3, 11, 12].forEach(c => R(c).setBackground('#fff8d6'));
  R(16).setFontColor('#6E6A62');
  R(17).setFontColor('#6E6A62').setWrap(false);
  const anchos = [36, 210, 70, 80, 120, 110, 80, 90, 80, 90, 105, 90, 95, 80, 100, 200, 260];
  anchos.forEach((w, i) => inv.setColumnWidth(i + 1, w));
  inv.getRange(8, 1, 1, 18).setFontWeight('bold');

  // Formato condicional: se rehace solo el de la tabla (A9:R)
  const tabla = inv.getRange(9, 1, n, 18);
  const otras = inv.getConditionalFormatRules().filter(r => !r.getRanges().some(g => g.getRow() >= 9 && g.getColumn() <= 18));
  const B = SpreadsheetApp.newConditionalFormatRule;
  otras.push(
    B().whenFormulaSatisfied(fx('=AND(ISNUMBER($C9),$C9<=0)')).setBackground('#FBE6E4').setFontColor('#B3261E').setRanges([inv.getRange(9, 3, n, 1)]).build(),
    B().whenFormulaSatisfied(fx('=AND(ISNUMBER($D9),$D9>0)')).setBold(true).setRanges([inv.getRange(9, 4, n, 1)]).build(),
    B().whenFormulaSatisfied(fx('=AND(ISNUMBER($N9),$N9<0)')).setFontColor('#B3261E').setRanges([inv.getRange(9, 14, n, 1)]).build(),
    B().whenFormulaSatisfied(fx('=AND(ISNUMBER($N9),$N9<1/4)')).setFontColor('#94560F').setRanges([inv.getRange(9, 14, n, 1)]).build(),
    B().whenFormulaSatisfied('=ISEVEN(ROW())').setBackground('#F7F6F2').setRanges([inv.getRange(9, 1, n, 2), inv.getRange(9, 4, n, 7), inv.getRange(9, 13, n, 5)]).build()
  );
  inv.setConditionalFormatRules(otras);

  // Ordenar por: agrega "Más vendidos"
  const ord = ['Prenda (A → Z)', 'Categoría', 'Más stock', 'Más vendidos', 'Precio más alto', 'Mayor margen', 'Más reciente'];
  inv.getRange('L4').setDataValidation(SpreadsheetApp.newDataValidation().requireValueInList(ord, true).setAllowInvalid(false).build());
  SpreadsheetApp.flush();
  Logger.log('A9: ' + inv.getRange('A9').getDisplayValue() + ' | B9: ' + inv.getRange('B9').getDisplayValue() + ' | C9: ' + inv.getRange('C9').getDisplayValue() + ' | filas: ' + inv.getRange('O4').getDisplayValue());
}

function volverBuscadorAnterior() {
  const inv = SpreadsheetApp.getActive().getSheetByName('INVENTARIO'), props = PropertiesService.getDocumentProperties();
  const f = props.getProperty('BW_A9_ANTERIOR'), h = props.getProperty('BW_HEAD_ANTERIOR');
  if (!f) throw new Error('No hay diseño anterior guardado.');
  inv.getRange('A9').setFormula(f);
  props.setProperty('F_INV_A9', f);
  if (h) inv.getRange(8, 1, 1, 18).setValues([JSON.parse(h)]);
  Logger.log('Buscador devuelto al diseño anterior. Ojo: Precios.gs también debe volver al mapa de columnas anterior.');
}
