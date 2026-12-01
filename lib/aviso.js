// Aviso al cotizar cuando ya hay una liquidación activa para el mismo servicio
export function avisoActiva(a) {
  if (a.estado === 'FACTURADA') return `Ya facturado (factura ${a.factura_numero}). Para volver a liquidar, facturación debe anular la factura con nota de crédito.`;
  if (a.estado === 'EN_REVISION') return `Facturación está revisando LQ-${String(a.id).padStart(6, '0')}. Pide que la observe si necesitas corregirla.`;
  if (a.estado === 'OBSERVADA') return `LQ-${String(a.id).padStart(6, '0')} v${a.version} fue observada por facturación. Corrige y emite: la nueva versión la reemplaza.`;
  return `Ya existe la liquidación LQ-${String(a.id).padStart(6, '0')} v${a.version} pendiente de facturar (${Number(a.total).toFixed(2)}). Si emites, la reemplaza.`;
}
