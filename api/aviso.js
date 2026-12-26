import { createClient } from '@supabase/supabase-js';

export default async function handler(req, res) {
  if (!process.env.AVISO_SECRET || req.headers['x-secret'] !== process.env.AVISO_SECRET) return res.status(401).end();
  const p = req.body.record;
  const db = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_SERVICE_KEY);
  const { data: j } = await db.from('jugadores').select('nombre,cedula,telefono,saldo').eq('id', p.jugador).single();

  let text = `${p.tipo === 'deposito' ? '🟢 DEPÓSITO' : '🔴 RETIRO'} de ${p.monto} Bs\n\n`
    + `👤 ${j?.nombre ?? 'Sin nombre'}\nC.I.: ${j?.cedula ?? '-'}\nTeléfono: ${j?.telefono ?? '-'}\nSaldo actual: ${j?.saldo ?? '-'} Bs\n\n`;
  text += p.tipo === 'deposito'
    ? `Referencia: ${p.referencia}`
    : `Pagar a:\n${p.banco}\nTel: ${p.telefono}\nC.I.: ${p.cedula}\nPaga primero y luego aprueba.`;

  const r = await fetch(`https://api.telegram.org/bot${process.env.TELEGRAM_TOKEN}/sendMessage`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ chat_id: process.env.TELEGRAM_CHAT_ID, text, reply_markup: { inline_keyboard: [[
      { text: '✅ Aprobar', callback_data: `si:${p.id}` }, { text: '❌ Rechazar', callback_data: `no:${p.id}` }]] } })
  });
  res.status(r.ok ? 200 : 502).end();
}
