// Recibe los botones Aprobar / Rechazar
import { createClient } from '@supabase/supabase-js';

export default async function handler(req, res) {
  const secret = process.env.TELEGRAM_SECRET;
  if (!secret || req.headers['x-telegram-bot-api-secret-token'] !== secret) return res.status(401).end();
  const q = req.body.callback_query;
  if (!q || String(q.from.id) !== process.env.TELEGRAM_CHAT_ID) return res.status(200).end();
  const [accion, id] = q.data.split(':');
  const db = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_SERVICE_KEY);
  const { data, error } = await db.rpc('resolver_pago', { p_id: Number(id), p_ok: accion === 'si' });
  await fetch(`https://api.telegram.org/bot${process.env.TELEGRAM_TOKEN}/answerCallbackQuery`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ callback_query_id: q.id, text: error ? 'Error, intenta de nuevo' : data, show_alert: true })
  });
  res.status(200).end();
}
