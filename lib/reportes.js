// Filtros comunes de reportes sobre liq.v_seguimiento
export function filtros(sp) {
  const hoy = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
  const d = new Date(hoy); d.setMonth(d.getMonth() - 3); d.setDate(1);
  const desde = /^\d{4}-\d{2}-\d{2}$/.test(sp.desde || '') ? sp.desde : d.toISOString().slice(0, 10);
  const hasta = /^\d{4}-\d{2}-\d{2}$/.test(sp.hasta || '') ? sp.hasta : hoy;
  const cliente = (sp.cliente || '').trim();
  const pruebas = sp.pruebas === '1';
  return { desde, hasta, cliente, pruebas,
    where: `(emitido_en AT TIME ZONE 'America/Lima')::date BETWEEN $1 AND $2 AND ($3 = '' OR cliente = $3) AND ($4 OR origen = 'REAL')`,
    params: [desde, hasta, cliente, pruebas] };
}
