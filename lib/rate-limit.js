// Lightweight in-memory rate limiter for our serverless endpoints.
//
// Keyed by client IP + a route name, using a fixed-window counter. This lives
// in module memory, so it protects each warm function instance and resets on
// cold starts. That's plenty for a small app — it stops someone hammering an
// endpoint in a loop.
//
// If we ever need hardened, region-wide limits that survive cold starts, swap
// the `buckets` Map for Upstash Redis (@upstash/ratelimit) — the call site
// below stays the same.

const buckets = new Map(); // key -> { count, resetAt }
let lastSweep = 0;

// Drop expired buckets occasionally so the Map can't grow without bound.
function sweep(now) {
  if (now - lastSweep < 60_000) return;
  lastSweep = now;
  for (const [key, b] of buckets) {
    if (now > b.resetAt) buckets.delete(key);
  }
}

function clientIp(req) {
  const fwd = req.headers['x-forwarded-for'];
  if (fwd) return String(fwd).split(',')[0].trim();
  return req.socket?.remoteAddress || 'unknown';
}

// Returns true if the request is allowed, false if it was rate-limited.
// When false, this has already sent a 429 response — the caller should return.
export function rateLimit(req, res, { limit = 60, windowMs = 60_000, name = 'default' } = {}) {
  const now = Date.now();
  sweep(now);

  const key = `${name}:${clientIp(req)}`;
  let b = buckets.get(key);
  if (!b || now > b.resetAt) {
    b = { count: 0, resetAt: now + windowMs };
    buckets.set(key, b);
  }
  b.count++;

  const remaining = Math.max(0, limit - b.count);
  res.setHeader('X-RateLimit-Limit', String(limit));
  res.setHeader('X-RateLimit-Remaining', String(remaining));
  res.setHeader('X-RateLimit-Reset', String(Math.ceil(b.resetAt / 1000)));

  if (b.count > limit) {
    const retryAfter = Math.ceil((b.resetAt - now) / 1000);
    res.setHeader('Retry-After', String(retryAfter));
    res.status(429).json({ error: 'Too many requests — slow down a moment and try again.' });
    return false;
  }
  return true;
}
