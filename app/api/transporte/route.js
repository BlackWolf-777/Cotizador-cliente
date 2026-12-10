import { usuarioDe } from '@/lib/perfil';
import { q, tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { puede } from '@/lib/perfil';
import { contexto, COLS_SERVICIO, hoyLima } from '@/lib/tr';

export const dynamic = 'force-dynamic';

const NIEGA = {
  transporte_solicitar: 'Tu perfil no registra solicitudes de transporte.',
  transporte_operar: 'Solo Transporte o Supervisor confirman, asignan y registran el avance.',
  transporte_maestros: 'Tu perfil no edita direcciones, depósitos ni zonas.',
  transporte_reprogramar: 'Tu perfil no reprograma ni cancela servicios de transporte.',
};

// Lecturas del módulo de transporte. ?vista=
//   dia (fecha, op)          cupos por turno y servicios del día
//   cupos (fecha, op)        solo los cupos (también para el portal)
//   bl (bl, op)              contenedores del BL desde la data del DT y direcciones de su cliente
//   direcciones (cliente_id) direcciones activas del cliente
//   vacios                   impo con vacío pendiente de devolución
//   historial (desde, hasta, op, cliente, estado)
//   servicio (id)            un servicio con su bitácora
//   maestros                 depósitos, zonas y turnos
export async function GET(req) {
  try {
    const ctx = await contexto(req);
    if (ctx.error) return fail(ctx.error, 401);
    const p = Object.fromEntries(new URL(req.url).searchParams);
    const op = ['IMPO', 'EXPO'].includes(p.op) ? p.op : 'IMPO';
    const fecha = p.fecha || hoyLima();
    const soloCliente = ctx.portal ? ctx.cliente_id : null;

    switch (p.vista) {
      case 'maestros': {
        const [depositos, zonas, turnos] = await Promise.all([
          q(`SELECT codigo FROM tr.deposito WHERE activo ORDER BY codigo`),
          q(`SELECT codigo FROM tr.zona WHERE activo ORDER BY codigo`),
          q(`SELECT operacion, turno, orden, cupo_base FROM tr.turno ORDER BY operacion, orden`)]);
        return ok({ depositos: depositos.map((x) => x.codigo), zonas: zonas.map((x) => x.codigo), turnos, portal: ctx.portal, cliente: ctx.cliente || null });
      }
      case 'cupos':
        return ok({ cupos: await q(`SELECT * FROM tr.cupos($1::date, $2)`, [fecha, op]) });
      case 'dia': {
        if (ctx.portal) return fail('No autorizado', 403);
        const [cupos, servicios] = await Promise.all([
          q(`SELECT * FROM tr.cupos($1::date, $2)`, [fecha, op]),
          q(`SELECT ${COLS_SERVICIO} FROM tr.v_servicio v JOIN tr.turno t USING (operacion, turno)
             WHERE fecha_cita = $1::date AND operacion = $2 ORDER BY t.orden, (estado = 'CANCELADO'), cliente, bk, contenedor`, [fecha, op])]);
        return ok({ cupos, servicios });
      }
      case 'bl': {
        const bl = String(p.bl || '').toUpperCase().trim();
        if (!bl) return fail('Indica el BL o booking');
        let cnts = await q(`SELECT * FROM tr.contenedores_de_bl($1, $2)`, [bl, op]);
        const otraOp = cnts.length ? [] : await q(`SELECT operacion FROM tr.contenedores_de_bl($1) LIMIT 1`, [bl]);
        if (soloCliente) {
          const [k] = await q(`SELECT ruc FROM core.cliente WHERE id = $1`, [soloCliente]);
          cnts = cnts.filter((c) => k?.ruc && String(c.ruc) === String(k.ruc));
          if (!cnts.length) return ok({ contenedores: [], mensaje: `El BL ${bl} no figura a nombre de tu empresa en el Depósito Temporal (o aún no llega). Coordina con tu ejecutivo.` });
        }
        if (!cnts.length) return ok({ contenedores: [], mensaje: otraOp.length
          ? `El BL ${bl} es de ${otraOp[0].operacion === 'EXPO' ? 'exportación' : 'importación'}: cámbialo arriba.`
          : `El BL ${bl} no está en la data del DT (retiro directo del puerto o data aún no cargada). Puedes registrarlo manual.` });
        // Cliente: el de la data del DT (por RUC). Si no existe en el maestro, se crea al registrar.
        const c0 = cnts[0];
        const [cli] = c0.cliente_id ? await q(`SELECT id, razon_social, ruc FROM core.cliente WHERE id = $1`, [c0.cliente_id]) : [null];
        const direcciones = cli ? await q(`SELECT id, nombre, direccion, zona FROM tr.direccion WHERE cliente_id = $1 AND activo ORDER BY direccion`, [cli.id]) : [];
        // Lo último que se usó para este cliente (dirección, depósitos, resguardo)
        const [ultimo] = cli ? await q(`SELECT direccion_id, deposito_retiro, deposito_entrega, resguardo, facturar_a FROM tr.servicio
                                        WHERE cliente_id = $1 AND operacion = $2 ORDER BY id DESC LIMIT 1`, [cli.id, op]) : [null];
        return ok({ contenedores: cnts, cliente: cli || { id: null, razon_social: c0.cliente, ruc: c0.ruc }, direcciones, ultimo: ultimo || null });
      }
      case 'direcciones': {
        const id = soloCliente || Number(p.cliente_id);
        return ok({ direcciones: await q(`SELECT id, nombre, direccion, zona FROM tr.direccion WHERE cliente_id = $1 AND activo ORDER BY direccion`, [id]) });
      }
      case 'atrasados':
        return ok({ servicios: await q(`SELECT ${COLS_SERVICIO}, dias_atraso, motivo FROM tr.v_atrasados
                                        WHERE ($1::int IS NULL OR cliente_id = $1) ORDER BY fecha_cita, turno`, [soloCliente]) });
      case 'vacios':
        return ok({ servicios: await q(`SELECT ${COLS_SERVICIO}, semaforo FROM tr.v_vacios_pendientes
                                        WHERE ($1::int IS NULL OR cliente_id = $1) ORDER BY dias_a_sobreestadia NULLS LAST, fecha_cita`, [soloCliente]) });
      case 'historial': {
        const desde = p.desde || fecha, hasta = p.hasta || fecha;
        const servicios = await q(`SELECT ${COLS_SERVICIO} FROM tr.v_servicio
           WHERE fecha_cita BETWEEN $1::date AND $2::date AND ($3::text = '' OR operacion = $3)
             AND ($4::int IS NULL OR cliente_id = $4) AND ($5::text = '' OR core.norm(cliente) LIKE '%' || core.norm($5) || '%' OR bk ILIKE '%' || $5 || '%' OR contenedor ILIKE '%' || $5 || '%')
             AND ($6::text = '' OR estado = $6)
           ORDER BY fecha_cita DESC, turno, id DESC LIMIT 3000`,
          [desde, hasta, p.op || '', soloCliente, p.buscar || '', p.estado || '']);
        return ok({ servicios });
      }
      case 'servicio': {
        const [s] = await q(`SELECT ${COLS_SERVICIO} FROM tr.v_servicio WHERE id = $1 AND ($2::int IS NULL OR cliente_id = $2)`, [p.id, soloCliente]);
        if (!s) return fail('No existe el servicio', 404);
        const eventos = await q(`SELECT estado, momento, usuario, nota FROM tr.evento WHERE servicio_id = $1 ORDER BY momento, id`, [p.id]);
        return ok({ servicio: s, eventos });
      }
      default:
        return fail('Vista no válida');
    }
  } catch (e) { return fail(e); }
}

// Acciones: registrar | actualizar | cupo | direccion | direccion_baja | deposito | zona
export async function POST(req) {
  try {
    const ctx = await contexto(req);
    if (ctx.error) return fail(ctx.error, 401);
    const b = await req.json();
    // Reprogramar o cancelar lo puede hacer también quien registra (Ejecutivo); el resto del avance, Transporte o Supervisor
    const soloGestion = b.accion === 'actualizar' && ['REPROGRAMAR', 'CANCELADO'].includes(b.cambio?.estado);
    const permiso = soloGestion ? 'transporte_reprogramar' : { registrar: 'transporte_solicitar', actualizar: 'transporte_operar', cupo: 'transporte_operar',
      direccion: 'transporte_maestros', direccion_baja: 'transporte_maestros', deposito: 'transporte_maestros', zona: 'transporte_maestros' }[b.accion];
    if (!permiso) return fail('Acción no válida');
    if (ctx.portal ? b.accion !== 'registrar' : !puede(ctx.perfil, permiso)) return fail(ctx.portal ? 'No autorizado' : NIEGA[permiso], 403);
    const usuario = ctx.usuario;

    switch (b.accion) {
      case 'registrar': {
        const r = await tx(async (c) => (await c.query(`SELECT tr.registrar($1::jsonb, $2, $3) r`,
          [JSON.stringify(b.solicitud || {}), usuario, ctx.portal ? ctx.cliente_id : null])).rows[0].r);
        return ok({ servicios: r });
      }
      case 'actualizar': {
        const ids = (Array.isArray(b.ids) ? b.ids : [b.id]).map(Number).filter(Boolean);
        if (!ids.length) return fail('Indica el servicio');
        const r = await tx(async (c) => {
          const out = [];
          for (const id of ids) out.push((await c.query(`SELECT (tr.actualizar($1, $2::jsonb, $3)).*`, [id, JSON.stringify(b.cambio || {}), usuario])).rows[0]);
          return out;
        });
        return ok({ servicios: r });
      }
      case 'cupo': {
        const { fecha, operacion, turno, cupo } = b;
        if (!(Number(cupo) >= 0)) return fail('Cupo no válido');
        await q(`INSERT INTO tr.cupo (fecha, operacion, turno, cupo, actualizado_por) VALUES ($1, $2, $3, $4, $5)
                 ON CONFLICT (fecha, operacion, turno) DO UPDATE SET cupo = EXCLUDED.cupo, actualizado_por = EXCLUDED.actualizado_por, actualizado_en = now()`,
          [fecha, operacion, turno, Number(cupo), usuario]);
        return ok({ ok: true });
      }
      case 'direccion': {
        const { cliente_id, direccion, zona, nombre } = b;
        if (!cliente_id || !String(direccion || '').trim() || !zona) return fail('Falta cliente, dirección o zona');
        const [d] = await q(`INSERT INTO tr.direccion (cliente_id, nombre, direccion, zona) VALUES ($1, $2, upper(trim($3)), upper($4))
                             ON CONFLICT (cliente_id, nombre, direccion) DO UPDATE SET activo = true, zona = EXCLUDED.zona
                             RETURNING id, nombre, direccion, zona`, [cliente_id, String(nombre || '').trim(), direccion, zona]);
        return ok({ direccion: d });
      }
      case 'direccion_baja':
        await q(`UPDATE tr.direccion SET activo = false WHERE id = $1`, [b.id]);
        return ok({ ok: true });
      case 'deposito':
      case 'zona': {
        const cod = String(b.codigo || '').toUpperCase().trim().replace(/\s+/g, ' ');
        if (cod.length < 2) return fail('Indica el nombre');
        await q(`INSERT INTO tr.${b.accion} (codigo) VALUES ($1) ON CONFLICT (codigo) DO UPDATE SET activo = true`, [cod]);
        return ok({ codigo: cod });
      }
    }
  } catch (e) { return fail(e); }
}
