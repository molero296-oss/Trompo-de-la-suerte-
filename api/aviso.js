// Supabase lo llama cuando entra un pago nuevo
export default async function handler(req, res) {
  if (!process.env.AVISO_SECRET || req.headers['x-secret'] !== process.env.AVISO_SECRET) return res.status(401).end();
  const p = req.body.record;
  const text = `${p.tipo.toUpperCase()} de ${p.monto} Bs\n` + (p.tipo === 'deposito'
    ? `Referencia: ${p.referencia}` : `${p.banco}\nTel: ${p.telefono}\nC.I.: ${p.cedula}\nPaga primero y luego aprueba.`);
  const r = await fetch(`https://api.telegram.org/bot${process.env.TELEGRAM_TOKEN}/sendMessage`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ chat_id: process.env.TELEGRAM_CHAT_ID, text, reply_markup: { inline_keyboard: [[
      { text: '✅ Aprobar', callback_data: `si:${p.id}` }, { text: '❌ Rechazar', callback_data: `no:${p.id}` }]] } })
  });
  res.status(r.ok ? 200 : 502).end();
}
