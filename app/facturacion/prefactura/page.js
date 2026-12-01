import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { fecha } from '@/lib/format';
import { codigoLq, codigoFactura } from '@/lib/liq';
import { enLetras } from '@/lib/letras';
import { EMISOR } from '@/lib/ubl';
import { perfilValido, puede } from '@/lib/perfil';
import Imprimir from './Imprimir';
import Emitir from './Emitir';
import './factura.css';

export const dynamic = 'force-dynamic';
export const metadata = { title: 'Factura · Cotizador DT' };

// Representación impresa con el diseño de una factura electrónica real.
// ?ids=1,2 → PREFACTURA (aún no emitida) · ?factura=ID → FACTURA ELECTRÓNICA emitida desde el cotizador
const SERVICIO = { FCL: 'T.A.IMPORTACION', CS_MENSUAL: 'ALMACENAJE CARGA SUELTA', CS_DEPOSITO: 'DEPOSITO SIMPLE' };
const n5 = (v) => Number(v).toFixed(5);
const ymd = (d) => (d ? String(d instanceof Date ? d.toISOString() : d).slice(0, 10).replace(/-/g, '') : '');
const dmy = (d) => fecha(d instanceof Date ? d.toISOString() : d);

export default async function Representacion({ searchParams }) {
  const sp = await searchParams;
  const [fac] = sp.factura ? await q('SELECT * FROM liq.factura WHERE id = $1', [Number(sp.factura)]) : [null];
  const ids = fac ? (await q('SELECT liquidacion_id FROM liq.factura_liquidacion WHERE factura_id = $1', [fac.id])).map((r) => Number(r.liquidacion_id))
    : String(sp.ids || '').split(',').map(Number).filter(Boolean);
  const ls = ids.length ? await q(`SELECT l.*, coalesce(l.facturar_ruc, c.ruc) ruc, coalesce(l.facturar_razon, c.razon_social) razon,
      d.nave, d.puerto_origen, d.orden_servicio, d.mercaderia, d.cod_agencia, d.agencia_aduana, d.ruc_agencia_aduana
    FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id
    LEFT JOIN LATERAL (SELECT * FROM dt.contenedor d WHERE d.contenedor = l.contenedor AND d.bk = l.bl LIMIT 1) d ON l.tipo = 'FCL'
    WHERE l.id = ANY ($1::bigint[]) ORDER BY l.fecha_retiro, l.id`, [ids]) : [];
  if (!ls.length) return <div className="alert alto">No hay liquidaciones seleccionadas.</div>;

  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  const clientes = new Set(ls.map((l) => String(l.ruc ?? l.razon)));
  const tasa = Number((await q(`SELECT valor FROM core.parametro WHERE clave = 'IGV'`))[0].valor);
  const hoy = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
  const fDoc = fac ? fac.fecha_emision : hoy;
  const venceD = fac?.fecha_vencimiento || (() => { const d = new Date(hoy); d.setDate(d.getDate() + 30); return d.toISOString().slice(0, 10); })();
  const l0 = ls[0];
  const tot = ls.reduce((a, l) => ({ neto: a.neto + Number(l.neto), igv: a.igv + Number(l.igv), total: a.total + Number(l.total) }), { neto: 0, igv: 0, total: 0 });
  const codigos = await q('SELECT rubro, puerto, codigo_material FROM tarifas.codigo_facturacion');
  const lineas = ls.flatMap((l) => l.json.lineas.map((x) => ({ ...x, cod: codigoFactura(codigos, x.rubro, l.json.servicio?.operador_portuario),
    cnt: ls.length > 1 ? (l.tipo === 'FCL' ? l.contenedor : codigoLq(l.id)) : null })));
  const sinCodigo = lineas.filter((x) => x.rubro != null && !x.cod.esMaterial).length;
  const [serie, corr] = fac ? fac.numero.split('-') : ['PF', String(ls.map((l) => l.id).join('-'))];
  const emitible = !fac && puede(perfil, 'facturar') && clientes.size === 1 && ls.every((l) => ['EMITIDA', 'EN_REVISION'].includes(l.estado));
  const sugerido = emitible ? (await q(`SELECT liq.siguiente_numero('F001') n`))[0].n : null;

  return (
    <>
      <Imprimir facturaId={fac?.id} xml={!!fac?.xml} />
      {clientes.size > 1 && <div className="alert alto no-print">Las liquidaciones son de clientes distintos: una factura debe ser de un solo cliente.</div>}
      {!fac && ls.some((l) => l.estado === 'FACTURADA') && <div className="alert medio no-print">Alguna de estas liquidaciones ya está facturada.</div>}
      {sinCodigo > 0 && <div className="alert medio no-print">{sinCodigo} línea(s) sin código de material: se muestra el rubro en gris.
        Facturación lo completa en <a href="/tarifario/codigos">Tarifario → Códigos de facturación</a>.</div>}
      {emitible && <Emitir ids={ids} sugerido={sugerido} ruc={l0.ruc} total={tot.total} />}

      <div className="fx">
        <div className="fx-top">
          <div className="fx-logo"><span className="fx-marca"><i className="fx-ico" />DT DEMO</span>
            <div className="fx-emisor"><b>{EMISOR.razon}</b><div>{EMISOR.direccion}</div><div>CALLAO , CALLAO , CALLAO</div></div></div>
          <div className="fx-doc">
            <div className="fx-ruc">R.U.C. {EMISOR.ruc}</div>
            <div className="fx-tipo">{fac ? 'FACTURA ELECTRONICA' : 'PRE-FACTURA'}</div>
            <div className="fx-num">{serie} &nbsp;Nº {fac ? corr : corr}</div>
          </div>
        </div>

        <div className="fx-fila">
          <div className="fx-box fx-cli">
            <div className="fx-2"><span>Sres.</span><span>Código: <b>—</b></span></div>
            <div>{l0.razon}</div>
            <div className="fx-tenue">Dirección fiscal: pendiente (se tomará del maestro de clientes)</div>
            <div className="fx-2" style={{ marginTop: 6 }}><span>Num. RUC: &nbsp;{l0.ruc ?? 'PENDIENTE'}</span><span>Servicio: &nbsp;{SERVICIO[l0.tipo] || l0.tipo}</span></div>
            <div>Dirección donde se presta el servicio: &nbsp;{EMISOR.lugar}</div>
            <div className="fx-2"><span>Fecha Doc.: &nbsp;{dmy(fDoc)}</span><span>Forma de Pago: &nbsp;Crédito</span></div>
          </div>
          <div className="fx-pago">
            <div>Cuotas: &nbsp;&nbsp;01</div>
            <div>Fecha de vencimiento: &nbsp;{dmy(venceD)}</div>
            <div>Monto Pendiente: &nbsp;$ &nbsp;{tot.total.toFixed(2)}</div>
          </div>
        </div>

        <div className="fx-box fx-refs">
          <div>Referencias:</div>
          {ls.map((l) => { const s = l.json.servicio || {}; return l.tipo === 'FCL' ? (
            <div className="fx-refgrid" key={l.id}>
              <span>NAVE: {l.nave || ''}</span><span>FEC.LLEGADA: </span><span>PTO.ORIGEN: {l.puerto_origen || ''}</span>
              <span>CONOC.CAR: {l.bl}</span><span>O/S: &nbsp;{l.orden_servicio || ''}</span><span>CONTENEDOR: {l.contenedor} {s.isotype || ''}</span>
              <span>M3:</span><span>NRO.MANIF: </span><span>DIAS ALMAC.: {String(s.dias_en_deposito ?? 0).padStart(3, '0')}</span>
              <span>CANTIDAD: 0000001</span><span className="fx-merc">MERCADERIA: {l.mercaderia || ''}</span><span>PESO: </span>
            </div>) : (
            <div className="fx-refgrid" key={l.id}>
              <span>CONOC.CAR: {l.bl}</span><span>{s.desde ? `PERIODO: ${fecha(s.desde)} AL ${fecha(s.hasta)}` : `INGRESO: ${ymd(s.fecha_ingreso)}`}</span>
              <span>O/S: {s.orden_servicio || ''}</span>
              {s.bultos != null && <span>CANTIDAD: {Number(s.bultos)} {s.unidad_bulto || ''}</span>}
            </div>); })}
        </div>

        <div className="fx-box fx-det">
          <table><thead><tr><th>Cod. Mat</th><th className="fx-desc">Descripción Material</th><th className="n">Cantidad<br />Aplicada</th>
            <th className="n">Importe Tarifa</th><th className="n">Precio Venta<br />Unitario</th><th className="n">Importe</th></tr></thead>
            <tbody>{lineas.map((x, i) => <tr key={i}><td style={x.cod.esMaterial ? undefined : { color: '#999' }} title={x.cod.esMaterial ? `Rubro ${x.rubro}` : 'Rubro: falta su código de material en el maestro'}>{x.cod.codigo ?? ''}</td><td>{x.concepto}{x.cnt && <span className="fx-tenue"> · {x.cnt}</span>}</td>
              <td className="n">{n5(x.cantidad)}</td><td className="n">{n5(x.tarifa)}</td><td className="n">{n5(Number(x.tarifa) * (1 + tasa))}</td>
              <td className="n">{Number(x.neto).toFixed(2)}</td></tr>)}</tbody></table>
          <div className="fx-ag">
            <div><span>COD.AG.ADUANA:</span>{l0.cod_agencia || ''}<span className="fx-sep">NRO.RUC:</span>{l0.ruc_agencia_aduana || ''}</div>
            <div><span>AG.ADUANA:</span>{l0.agencia_aduana || ''}</div>
            <div><span>DIRECCION:</span></div>
            <div><span>COD SUNAT:</span><span className="fx-sep">DEP.AUTORIZADO:</span></div>
            <div><span>COD BANCO:</span>0000</div>
            <div><span>CHEQUE:</span>000000000000</div>
            <div><span>DOC RELACIONADO:</span>{ls.map((l) => codigoLq(l.id)).join(' ')}<span className="fx-sep">TOTAL GENERAL:</span>{tot.total.toFixed(2)}</div>
          </div>
        </div>

        <div className="fx-box fx-pie">
          <div className="fx-pie-izq">
            <div className="fx-son">SON: {enLetras(tot.total).replace('/100', ' /100').replace('DÓLARES', 'DOLARES')}</div>
            <div className="fx-venc">VENCIDO EL PLAZO DE PAGO SE COBRARÁN INTERESES, MORAS Y GASTOS ADMINISTRATIVOS</div>
          </div>
          <table className="fx-tot"><tbody>
            {[['OP. GRAVADA', tot.neto], ['OP. INAFECTA', 0], ['OP. EXONERADA', 0], ['OP. GRATUITAS', 0], ['OTROS CARGOS', 0], ['I.S.C.', 0], ['I.G.V.', tot.igv], ['IMPORTE TOTAL', tot.total]]
              .map(([k, v]) => <tr key={k}><td>{k}</td><td>$</td><td className="n">{Number(v).toFixed(2)}</td></tr>)}</tbody></table>
        </div>

        <div className="fx-foot">
          <div className="fx-qr">{fac ? 'QR' : 'SIN QR'}</div>
          {fac ? <div>Emitida desde el cotizador · XML UBL 2.1 generado · <b>envío a SUNAT simulado (piloto)</b><br />
            Representación impresa de la factura electrónica · huella {fac.xml_hash?.slice(0, 16)}</div>
            : <div><b>PRE-FACTURA: documento referencial, sin valor tributario.</b><br />Al emitirla se genera la factura electrónica y su XML para SUNAT.</div>}
        </div>
      </div>
    </>
  );
}
