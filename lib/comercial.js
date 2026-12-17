// Módulo Comercial: el acuerdo se edita en pantalla y se guarda como una ficha más.
// Para no duplicar reglas, la ficha editada se convierte en el mismo Excel de la ficha de acuerdo
// y pasa por leerFicha (mismas validaciones) y por tarifas.cargar_ficha (misma carga y cierre de vigencias).
import * as XLSX from 'xlsx';
import { q } from './db';
import { leerFicha, CAT } from './ficha';

const NEGOCIADO = /\s*·?\s*Negociado por\s+(.+)$/i;

// Tarifario de la base → ficha (códigos, no etiquetas) lista para editar
export async function fichaDeTarifario(id) {
  const [t] = await q(`SELECT t.*, c.tipo tipo_parte, c.razon_social, c.ruc, c.nombre_corto, c.alias, c.comercial
    FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id WHERE t.id = $1`, [id]);
  if (!t) return null;
  const reglas = await q(`SELECT * FROM tarifas.regla WHERE tarifario_id = $1 AND activo ORDER BY orden, id`, [id]);
  const per = await q('SELECT * FROM tarifas.cs_periodo WHERE tarifario_id = $1 ORDER BY periodo', [id]);
  const m = String(t.notas || '').match(NEGOCIADO);
  // Condiciones del servicio por defecto (textos generales): punto de partida si el acuerdo aún no tiene las suyas por escrito
  const generales = (await textosPropuesta(t.operacion)).filter((x) => x.seccion === 'CONDICIONES').map((x) => x.texto).join('\n');
  const notas = m ? String(t.notas).replace(NEGOCIADO, '').trim() || null : t.notas;
  return {
    tarifario: { id: t.id, codigo: t.codigo, vigente_desde: t.vigente_desde, vigente_hasta: t.vigente_hasta, documento: t.documento,
      contacto: t.contacto, cargado_por: t.cargado_por, creado_en: t.creado_en, operacion: t.operacion, comercial: t.comercial, condiciones_generales: generales },
    acuerdo: {
      tipo_parte: t.tipo_parte, razon_social: t.razon_social, ruc: t.ruc ? String(t.ruc) : null, nombre_corto: t.nombre_corto,
      alias: (t.alias || []).join('; '), operacion: t.operacion, nombre: t.nombre, vigente_desde: null, vigente_hasta: null,
      terminal: t.terminal || 'CALLAO', mercaderia: (t.mercaderia || []).join('; '), dias_libres: t.dias_libres,
      umbral_kg: t.umbral_kg != null ? Number(t.umbral_kg) : null, codigo: null, documento: null,
      negociado_por: m ? m[1].trim() : null, notas, contacto: t.contacto, condiciones: t.condiciones || generales || null,
    },
    conceptos: reglas.map((r) => ({
      regla_id: r.id, rubro: r.codigo_rubro, concepto: r.concepto, disparador: r.disparador, monto: Number(r.monto), monto_anterior: Number(r.monto),
      unidad: r.unidad, puerto: r.puerto, tipo_carga: r.tipo_carga, tamano: r.tamano, clase_cnt: r.clase_cnt, grupo_imo: r.grupo_imo, unidad_negocio: r.unidad_negocio,
      removible: !!r.removible, linea: r.linea || 'TODAS', rango_tipo: r.rango_tipo, rango_desde: r.rango_desde != null ? Number(r.rango_desde) : null,
      rango_hasta: r.rango_hasta != null ? Number(r.rango_hasta) : null, escenario: r.escenario, pendiente: r.pendiente,
    })),
    periodos: per.map((p) => ({ periodo: p.periodo, dia_desde: p.dia_desde, dia_hasta: p.dia_hasta, rubro: p.codigo_rubro,
      tarifa_menor: Number(p.tarifa_menor), tarifa_mayor: Number(p.tarifa_mayor),
      tarifa_menor_anterior: Number(p.tarifa_menor), tarifa_mayor_anterior: Number(p.tarifa_mayor) })),
  };
}

// Ficha (JSON) → libro Excel con el formato de la ficha → leerFicha. Devuelve { ficha, errores, avisos } como la carga por Excel.
export function validarFicha(f) {
  const a = f?.acuerdo || {};
  const v = (x) => (x === undefined || x === '' ? null : x);
  const acuerdo = [['Dato', 'Valor'], ...CAT.campos_acuerdo.map((c) => [c.etiqueta, v(a[c.clave])])];
  const conceptos = [CAT.columnas_conceptos.map((c) => c.etiqueta), ...(f?.conceptos || []).map((x) => CAT.columnas_conceptos.map((c) =>
    c.clave === 'removible' ? (x.removible ? 'SI' : 'NO') : v(x[c.clave])))];
  const periodos = [CAT.columnas_periodos.map((c) => c.etiqueta), ...(f?.periodos || []).map((p) => CAT.columnas_periodos.map((c) => v(p[c.clave])))];
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(acuerdo), '1. Acuerdo');
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(conceptos), '2. Conceptos');
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(periodos), '3. Periodos CS');
  const r = leerFicha(XLSX, wb);
  if (r.ficha) {
    r.ficha.acuerdo.contacto = v(a.contacto) ? String(a.contacto).trim() : null;
    r.ficha.acuerdo.version_de = a.version_de ? Number(a.version_de) : null;
    r.ficha.acuerdo.condiciones = v(a.condiciones) ? String(a.condiciones).trim().slice(0, 8000) : null;
  }
  return r;
}

// Acuerdos vigentes y clientes con movimiento sin acuerdo (para la bandeja de Comercial)
export async function bandeja() {
  const acuerdos = await q(`
    SELECT t.id, t.codigo, t.nombre, t.operacion, t.terminal, t.mercaderia, t.vigente_desde, t.vigente_hasta, t.documento, t.contacto,
           t.cargado_por, t.creado_en, c.id cliente_id, c.razon_social, c.ruc, c.tipo tipo_parte, c.comercial,
           (SELECT count(*) FROM tarifas.tarifario v WHERE v.cliente_id = t.cliente_id AND v.operacion = t.operacion
              AND v.terminal IS NOT DISTINCT FROM t.terminal AND v.mercaderia IS NOT DISTINCT FROM t.mercaderia)::int versiones,
           (SELECT max(v.vigente_desde) FROM tarifas.tarifario v WHERE v.cliente_id = t.cliente_id AND v.operacion = t.operacion
              AND v.terminal IS NOT DISTINCT FROM t.terminal AND v.mercaderia IS NOT DISTINCT FROM t.mercaderia AND v.vigente_desde > current_date) programada
    FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id
    WHERE t.vigente_desde <= current_date AND (t.vigente_hasta IS NULL OR t.vigente_hasta >= current_date)
    ORDER BY c.razon_social, t.operacion, t.terminal, t.vigente_desde DESC`);
  // Clientes con contenedores en los últimos 12 meses que no tienen acuerdo propio ni lo traen por su agencia
  const sin = await q(`
    WITH mov AS (
      SELECT d.ruc_cliente ruc, max(d.cliente) cliente, count(*)::int cnts, max(d.fecha_ingreso_balanza)::date ultimo,
             count(*) FILTER (WHERE d.agencia_aduana IS NOT NULL AND EXISTS (
               SELECT 1 FROM core.cliente g JOIN tarifas.tarifario ta ON ta.cliente_id = g.id
               WHERE g.tipo = 'AGENCIA' AND (ta.vigente_hasta IS NULL OR ta.vigente_hasta >= current_date)
                 AND core.norm(d.agencia_aduana) = ANY (SELECT core.norm(x) FROM unnest(g.alias || g.razon_social || g.nombre_corto) x)))::int por_agencia
      FROM dt.contenedor d WHERE d.fecha_ingreso_balanza >= current_date - 365 AND d.ruc_cliente IS NOT NULL
      GROUP BY d.ruc_cliente)
    SELECT m.*, c.id cliente_id, coalesce(c.razon_social, m.cliente) razon_social
    FROM mov m LEFT JOIN core.cliente c ON c.ruc = m.ruc
    WHERE NOT EXISTS (SELECT 1 FROM tarifas.tarifario t WHERE t.cliente_id = c.id AND (t.vigente_hasta IS NULL OR t.vigente_hasta >= current_date))
    ORDER BY m.cnts DESC LIMIT 60`);
  return { acuerdos, sin };
}

// Nombres de los comerciales ya asignados (para elegir en la lista)
export const comerciales = async () => (await q(`SELECT DISTINCT comercial FROM core.cliente WHERE comercial IS NOT NULL ORDER BY 1`)).map((r) => r.comercial);

export const textosPropuesta = (op) => q(`SELECT * FROM tarifas.texto_propuesta WHERE operacion IN ('TODAS', $1) ORDER BY seccion, orden, id`, [op]);
