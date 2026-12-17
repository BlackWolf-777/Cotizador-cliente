import * as XLSX from 'xlsx';
import { q } from '@/lib/db';
import { fail } from '@/lib/api';
import { CAT, etiquetaDisparador, etiquetaOperacion } from '@/lib/ficha';

export const runtime = 'nodejs';

// Descarga un tarifario como Ficha de acuerdo comercial: sirve de ejemplo y de base para una nueva vigencia.
export async function GET(_req, { params }) {
  const { id } = await params;
  // "blanco": ficha vacía (las opciones válidas van en la hoja Listas)
  const [t] = id === 'blanco' ? [{ codigo: 'EN_BLANCO', alias: [] }] : await q(`SELECT t.*, c.tipo tipo_parte, c.razon_social, c.ruc, c.nombre_corto, c.alias
    FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id WHERE t.id = $1`, [id]);
  if (!t) return fail('No existe', 404);
  const reglas = id === 'blanco' ? [] : await q(`SELECT * FROM tarifas.regla WHERE tarifario_id = $1 AND activo ORDER BY orden, codigo_rubro NULLS LAST, puerto, tamano, grupo_imo`, [id]);
  const per = id === 'blanco' ? [] : await q('SELECT * FROM tarifas.cs_periodo WHERE tarifario_id = $1 ORDER BY periodo', [id]);

  const val = {
    tipo_parte: CAT.tipo_parte.find((x) => x.codigo === t.tipo_parte)?.etiqueta, razon_social: t.razon_social, ruc: t.ruc ? String(t.ruc) : null,
    nombre_corto: t.nombre_corto, alias: (t.alias || []).join('; '), operacion: etiquetaOperacion(t.operacion), nombre: t.nombre,
    vigente_desde: t.vigente_desde ?? null, vigente_hasta: t.vigente_hasta, dias_libres: t.dias_libres, umbral_kg: t.umbral_kg != null ? Number(t.umbral_kg) : null,
    terminal: CAT.terminal.find((x) => x.codigo === (t.terminal || 'CALLAO'))?.etiqueta, mercaderia: (t.mercaderia || []).join('; ') || null, codigo: t.codigo, documento: t.documento, negociado_por: null, notas: t.notas,
  };
  const acuerdo = [['Dato', 'Valor', 'Ayuda'], ...CAT.campos_acuerdo.map((c) => [c.etiqueta + (c.obligatorio ? ' *' : ''), val[c.clave] ?? null, c.ayuda])];
  const conceptos = [CAT.columnas_conceptos.map((c) => c.etiqueta), ...reglas.map((r) => [
    r.codigo_rubro, r.concepto, etiquetaDisparador(r.disparador), Number(r.monto),
    CAT.unidad.find((u) => u.codigo === r.unidad)?.etiqueta ?? r.unidad, r.puerto, r.tipo_carga, r.tamano, CAT.clase_cnt.find((x) => x.codigo === r.clase_cnt)?.etiqueta ?? r.clase_cnt, r.grupo_imo, r.unidad_negocio,
    r.removible ? 'SI' : 'NO', r.linea ?? 'TODAS', CAT.rango_tipo.find((x) => x.codigo === r.rango_tipo)?.etiqueta ?? null,
    r.rango_desde != null ? Number(r.rango_desde) : null, r.rango_hasta != null ? Number(r.rango_hasta) : null, r.escenario, r.pendiente])];
  const periodos = [CAT.columnas_periodos.map((c) => c.etiqueta), ...per.map((p) => [p.periodo, p.dia_desde, p.dia_hasta, p.codigo_rubro, Number(p.tarifa_menor), Number(p.tarifa_mayor)])];
  const instr = [['Ficha de acuerdo comercial (exportada del cotizador)'], [''],
    ['Para registrar una nueva vigencia: cambia "Vigente desde", borra el "Código" y ajusta los montos. Al subirla, el tarifario anterior se cierra solo.'],
    ['Para la plantilla con listas desplegables, descarga FICHA_ACUERDO_COMERCIAL.xlsx desde Tarifario → Cargar ficha.']];

  const wb = XLSX.utils.book_new();
  const hoja = (filas, cols) => { const ws = XLSX.utils.aoa_to_sheet(filas, { cellDates: true, dateNF: 'dd/mm/yyyy' }); ws['!cols'] = cols.map((w) => ({ wch: w })); return ws; };
  XLSX.utils.book_append_sheet(wb, hoja(instr, [120]), 'Instrucciones');
  XLSX.utils.book_append_sheet(wb, hoja(acuerdo, [38, 50, 90]), '1. Acuerdo');
  XLSX.utils.book_append_sheet(wb, hoja(conceptos, [8, 46, 40, 12, 12, 8, 10, 8, 8, 10, 12, 50]), '2. Conceptos');
  XLSX.utils.book_append_sheet(wb, hoja(periodos, [8, 8, 18, 8, 24, 26]), '3. Periodos CS');
  const listas = [['¿Cuándo se cobra?', 'Ayuda', 'Unidad', 'Puerto', 'Tipo de carga', 'Tamaño', 'Grupo IMO', 'Acuerdo con', 'Operación'],
    ...CAT.disparador.map((d, i) => [d.etiqueta, d.ayuda, CAT.unidad[i]?.etiqueta, CAT.puerto[i], CAT.tipo_carga[i], CAT.tamano[i], CAT.grupo_imo[i],
      CAT.tipo_parte[i]?.etiqueta, CAT.operacion[i]?.etiqueta])];
  XLSX.utils.book_append_sheet(wb, hoja(listas, [44, 80, 12, 8, 12, 8, 10, 22, 30]), 'Listas');
  const buf = XLSX.write(wb, { type: 'buffer', bookType: 'xlsx' });
  return new Response(buf, { headers: {
    'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'content-disposition': `attachment; filename="FICHA_${t.codigo}.xlsx"`,
  } });
}
