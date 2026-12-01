'use client';
// La prefactura se abre en otra pestaña: "Volver" la cierra; si se abrió en la misma, regresa a la página anterior
export default function Imprimir({ facturaId, xml }) {
  function volver() {
    if (window.opener || window.history.length <= 1) { window.close(); setTimeout(() => { window.location.href = '/facturacion'; }, 200); }
    else window.history.back();
  }
  return <div className="row no-print" style={{ justifyContent: 'flex-end', marginBottom: 10 }}>
    <button className="btn" onClick={volver}>Volver</button>
    {facturaId && <a className="btn" href={`/facturacion/factura/${facturaId}`}>Ver seguimiento</a>}
    {xml && <a className="btn" href={`/api/facturacion/xml?id=${facturaId}`}>Descargar XML</a>}
    <button className="btn" onClick={() => window.print()}>Imprimir / PDF</button></div>;
}
