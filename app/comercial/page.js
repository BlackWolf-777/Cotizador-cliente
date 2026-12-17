import Link from 'next/link';
import { cookies } from 'next/headers';
import { bandeja, comerciales } from '@/lib/comercial';
import Asignar from './Asignar';
import { fecha, num } from '@/lib/format';
import { perfilValido, puede } from '@/lib/perfil';
import { etiquetaOperacion } from '@/lib/ficha';

export const dynamic = 'force-dynamic';
export const metadata = { title: 'Comercial · Cotizador DT' };

export default async function Comercial({ searchParams }) {
  const filtro = (await searchParams).comercial || '';
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  const edita = puede(perfil, 'comercial');
  const [{ acuerdos: todos, sin }, nombres] = await Promise.all([bandeja(), comerciales()]);
  const cuenta = (n) => todos.filter((a) => (n === '-' ? !a.comercial : a.comercial === n)).length;
  const acuerdos = filtro ? todos.filter((a) => (filtro === '-' ? !a.comercial : a.comercial === filtro)) : todos;
  const q = (o) => new URLSearchParams(Object.entries(o).filter(([, v]) => v != null && v !== '')).toString();
  return (
    <>
      <div className="blhead"><h1>Comercial</h1>
        <div className="row"><Link className="btn" href="/comercial/textos">Textos de la propuesta</Link>
          {edita && <Link className="btn p" href="/comercial/editar?nuevo=1">Nuevo acuerdo</Link>}</div></div>
      <p className="sub">Actualiza las tarifas de cada acuerdo y descarga la propuesta en PDF. Cada cambio se guarda como una <b>nueva versión</b> desde la fecha que indiques:
        la anterior se cierra el día previo y nada se sobrescribe. El cotizador usa la versión vigente en la fecha de cada servicio.</p>
      {!edita && <div className="nota-rol" style={{ marginBottom: 12 }}>Con el perfil <b>{perfil === 'CONSULTA' ? 'Consulta' : perfil.toLowerCase()}</b> ves los acuerdos y descargas su PDF.
        Para actualizar tarifas, cambia al perfil <b>Comercial</b> en la barra lateral.</div>}

      <div className="card">
        <h2>Acuerdos vigentes ({acuerdos.length})</h2>
        <div className="row" style={{ gap: 6, marginBottom: 8 }}>
          <span className="muted">Comercial:</span>
          <Link className={`btn sm${!filtro ? ' p' : ''}`} href="/comercial">Todos ({todos.length})</Link>
          {nombres.map((n) => <Link key={n} className={`btn sm${filtro === n ? ' p' : ''}`} href={`/comercial?${q({ comercial: n })}`}>{n} ({cuenta(n)})</Link>)}
          <Link className={`btn sm${filtro === '-' ? ' p' : ''}`} href="/comercial?comercial=-">Sin asignar ({cuenta('-')})</Link>
        </div>
        <div className="tw"><table>
          <thead><tr><th>Cliente o agencia</th><th>Comercial</th><th>Operación</th><th>Vigente desde</th><th>Cotización</th><th>Atención</th><th className="n">Versiones</th><th></th></tr></thead>
          <tbody>{acuerdos.map((a) => (
            <tr key={a.id}>
              <td><b>{a.razon_social}</b>{a.tipo_parte === 'AGENCIA' && <span className="pill tag" style={{ marginLeft: 6 }}>Agencia</span>}
                <div className="muted" style={{ fontSize: 12 }}>{a.ruc ? 'RUC ' + a.ruc : 'Sin RUC'} · {a.codigo}</div></td>
              <td>{edita ? <Asignar clienteId={a.cliente_id} actual={a.comercial} nombres={nombres} /> : (a.comercial || <span className="muted">Sin asignar</span>)}
                {a.tipo_parte === 'AGENCIA' && a.comercial && <div className="muted" style={{ fontSize: 11 }}>Todos sus clientes</div>}</td>
              <td>{etiquetaOperacion(a.operacion)}{a.terminal === 'CHANCAY' && <span className="pill tag" style={{ marginLeft: 6 }}>Chancay</span>}
                {a.mercaderia?.length > 0 && <div className="muted" style={{ fontSize: 12 }}>Solo {a.mercaderia.join(', ')}</div>}</td>
              <td>{fecha(a.vigente_desde)}{a.programada && <div className="alert info" style={{ margin: '4px 0 0', padding: '2px 8px', fontSize: 12 }}>Nueva versión desde {fecha(a.programada)}</div>}</td>
              <td className="muted">{a.documento || '—'}</td>
              <td className="muted">{a.contacto || '—'}</td>
              <td className="n">{a.versiones}</td>
              <td style={{ whiteSpace: 'nowrap' }}>
                {edita && <Link className="btn sm p" href={`/comercial/editar?id=${a.id}`}>Actualizar tarifas</Link>}{' '}
                <a className="btn sm" href={`/api/comercial/${a.id}/pdf`} target="_blank" rel="noreferrer">PDF</a></td>
            </tr>))}</tbody></table></div>
      </div>

      <div className="card">
        <h2>Clientes con movimiento sin acuerdo propio</h2>
        <p className="muted" style={{ marginTop: 0 }}>Contenedores de los últimos 12 meses en la data del DT. Los que llegan por una agencia con acuerdo se cotizan con la tarifa de la agencia;
          el resto sale “sin acuerdo comercial” hasta que se registre el suyo.</p>
        {sin.length === 0 ? <p className="muted">Todos los clientes con movimiento tienen acuerdo.</p> : <div className="tw"><table>
          <thead><tr><th>Cliente</th><th>RUC</th><th className="n">Contenedores</th><th className="n">Vía agencia con acuerdo</th><th>Último ingreso</th><th></th></tr></thead>
          <tbody>{sin.map((s) => (
            <tr key={s.ruc}>
              <td><b>{s.razon_social}</b></td><td className="mono">{s.ruc}</td><td className="n">{num(s.cnts)}</td>
              <td className="n">{s.por_agencia ? num(s.por_agencia) : '—'}</td><td>{fecha(s.ultimo)}</td>
              <td>{edita && <Link className="btn sm" href={`/comercial/editar?${q({ nuevo: 1, ruc: s.ruc, razon: s.razon_social })}`}>Crear acuerdo</Link>}</td>
            </tr>))}</tbody></table></div>}
      </div>
    </>
  );
}
