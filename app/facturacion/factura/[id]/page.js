import Link from 'next/link';
import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { money, fecha, fechaHora } from '@/lib/format';
import { codigoLq } from '@/lib/liq';
import { perfilValido, puede } from '@/lib/perfil';
import Acciones from './Acciones';

export const dynamic = 'force-dynamic';

export default async function Factura({ params }) {
  const { id } = await params;
  const [f] = await q(`SELECT f.*, (SELECT numero FROM liq.factura n WHERE n.referencia_id = f.id LIMIT 1) nota_credito
    FROM liq.factura f WHERE f.id = $1`, [id]);
  if (!f) return <div className="alert alto">No existe la factura.</div>;
  const ls = await q(`SELECT l.* FROM liq.factura_liquidacion fl JOIN liq.liquidacion l ON l.id = fl.liquidacion_id WHERE fl.factura_id = $1 ORDER BY l.id`, [id]);
  const ev = await q(`SELECT DISTINCT ON (accion, en) * FROM liq.evento WHERE factura_id = $1 ORDER BY en, accion`, [id]);
  const mon = f.moneda || 'USD';
  const usd = (n) => money(n, mon);   // montos en la moneda de la factura
  const liquidado = ls.reduce((a, l) => a + Number(mon === 'PEN' ? l.total_pen : l.total), 0);
  const dif = Number(f.total) - liquidado;
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  const est = f.estado === 'EMITIDA' ? 'POR COBRAR' : f.estado === 'PAGADA' ? 'CANCELADA' : 'ANULADA';

  return (
    <>
      <p className="muted" style={{ margin: '0 0 6px' }}><Link href="/facturacion?vista=facturas">← Facturas</Link></p>
      <div className="blhead"><div><h1 className="mono">{f.numero}</h1>
        <p className="sub">{f.cliente_razon} · RUC {f.cliente_ruc ?? 'pendiente'} · emitida el {fecha(f.fecha_emision)} · en {mon === 'PEN' ? 'soles (S/)' : 'dólares (USD)'}</p></div>
        <span className={`pill ${f.estado === 'EMITIDA' ? 'POR_COBRAR' : f.estado}`} style={{ fontSize: 13 }}>{est}</span></div>
      <div className="grid kpis">
        <div className="card kpi"><div className="l">Liquidado</div><div className="v">{usd(liquidado)}</div><div className="s">{ls.length} liquidación(es)</div></div>
        <div className="card kpi"><div className="l">Facturado</div><div className="v">{usd(f.total)}</div><div className="s">neto {usd(f.neto)} · IGV {usd(f.igv)}</div></div>
        <div className="card kpi"><div className="l">Diferencia</div><div className="v" style={{ color: Math.abs(dif) >= 0.01 ? 'var(--err)' : undefined }}>{Math.abs(dif) >= 0.01 ? usd(dif) : 'Ninguna'}</div>
          <div className="s">{f.observacion || 'facturado menos liquidado'}</div></div>
        {f.estado === 'PAGADA' && <div className="card kpi"><div className="l">Cancelada</div><div className="v">{fecha(f.pagado_en)}</div></div>}
        {f.estado === 'ANULADA' && <div className="card kpi"><div className="l">Anulada</div><div className="v" style={{ fontSize: 18 }}>{f.nota_credito ? 'NC ' + f.nota_credito : 'sin NC'}</div><div className="s">{f.anulado_motivo}</div></div>}
      </div>
      <div className="two">
        <div className="card tw"><h2>Liquidaciones</h2>
          <table><thead><tr><th>Liquidación</th><th>BL</th><th>Contenedor / tipo</th><th>Estado</th><th className="n">Total</th></tr></thead>
            <tbody>{ls.map((l) => <tr key={l.id}><td className="mono"><Link href={`/liquidacion/${l.id}`}>{codigoLq(l.id)}</Link> <span className="muted">v{l.version}</span></td>
              <td>{l.bl}</td><td className="mono">{l.tipo === 'FCL' ? l.contenedor : l.tipo}</td><td><span className={`pill ${l.estado}`}>{l.estado}</span></td><td className="n">{usd(mon === 'PEN' ? l.total_pen : l.total)}</td></tr>)}</tbody></table>
          <div className="row" style={{ marginTop: 10 }}>
            <a className="btn p" href={`/facturacion/prefactura?factura=${f.id}`}>Ver factura</a>
            {f.xml && <a className="btn" href={`/api/facturacion/xml?id=${f.id}`}>Descargar XML</a>}
            <a className="btn" href={`/api/facturacion/paquete?ids=${ls.map((l) => l.id).join(',')}`} download={`paquete-${f.numero}.json`}>Paquete JSON</a></div>
        </div>
        <div className="card"><h2>Bitácora</h2>
          <ul className="linea-tiempo">{ev.map((e) => <li key={e.id}><b>{e.accion === 'PAGO' ? 'Cancelada (pagada)' : e.accion === 'FACTURAR' ? 'Factura registrada' : e.accion === 'FACTURA_PARCIAL' ? 'Factura registrada (falta la otra moneda)' : e.accion === 'ANULAR' ? 'Anulada' : e.accion}</b>
            {e.comentario && <div>{e.comentario}</div>}<div className="cuando">{fechaHora(e.en)}{e.usuario ? ' · ' + e.usuario : ''}</div></li>)}
            <li><b>Registrada en el cotizador</b><div className="cuando">{fechaHora(f.registrado_en)}{f.registrado_por ? ' · ' + f.registrado_por : ''}{f.origen === 'IMPORTADO' ? ' · importada de TI' : f.origen === 'EMITIDO' ? ' · emitida desde el cotizador (XML UBL 2.1, envío a SUNAT simulado)' : ''}</div></li>
          </ul>
        </div>
      </div>
      {f.estado !== 'ANULADA' && (puede(perfil, 'facturar') ? <Acciones factura={{ id: f.id, estado: f.estado, numero: f.numero }} />
        : <div className="nota-rol">El pago y la anulación con nota de crédito los registra Facturación.</div>)}
    </>
  );
}
