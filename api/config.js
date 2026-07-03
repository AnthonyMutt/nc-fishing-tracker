// Hands the PUBLIC Supabase settings to the browser.
// These two values are safe to expose (the anon key is designed to live in
// client-side code). The SERVICE ROLE key is never read or sent here.
//
// Vercel's Supabase integration can name the injected vars a few different
// ways depending on how it was provisioned, so we check the common ones.
import { rateLimit } from '../lib/rate-limit.js';

export default function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');

  // Allow the native (Capacitor) app, served from a capacitor://localhost origin,
  // to read this. Only public values are returned, so a wildcard origin is safe.
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  if (req.method === 'OPTIONS') return res.status(204).end();

  // 60 requests/min per IP — config is fetched once on load, so this is generous.
  if (!rateLimit(req, res, { name: 'config', limit: 60, windowMs: 60_000 })) return;

  const url =
    process.env.SUPABASE_URL ||
    process.env.NEXT_PUBLIC_SUPABASE_URL ||
    process.env.SUPABASE_PROJECT_URL ||
    '';

  const anonKey =
    process.env.SUPABASE_ANON_KEY ||
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ||
    process.env.SUPABASE_KEY ||
    '';

  return res.status(200).json({
    url,
    anonKey,
    ready: Boolean(url && anonKey),
  });
}
