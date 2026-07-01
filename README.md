# 🎣 NC Fishing Tracker

A multiplayer freshwater-fishing checklist for North & South Carolina anglers. Log your catches, race your crew up the leaderboard, and keep a running tally of your "tackle graveyard" — all synced to the cloud and private to you.

**🌐 Live app: [fihtracker.com](https://fihtracker.com)**

<!-- Add a real screenshot: drop a PNG at docs/screenshot.png and it will render here -->
![NC Fishing Tracker screenshot](docs/screenshot.png)

---

## ✨ Features

- **Per-angler progress tracking** — check off freshwater species as you catch them across NC & SC.
- **Crews & friend invites** — invite friends by username and compare catches on a shared leaderboard.
- **Cloud sync** — your data follows you to any device via Supabase.
- **Private by default** — Row Level Security (RLS) means each user can only ever read or write their *own* data.
- **Retro arcade UI** — hand-built responsive interface, no framework, `Press Start 2P` styling.
- **"Tackle graveyard"** — a tongue-in-cheek counter for the lures and rods you've lost to the water gods.

## 🛠️ Tech Stack

| Layer | Technology |
|-------|-----------|
| Frontend | Vanilla **HTML / CSS / JavaScript** (zero-dependency single page) |
| Auth & Database | **Supabase** (Postgres, Auth, Row Level Security) |
| Serverless API | **Vercel Functions** (Node.js) |
| Hosting | **Vercel** |
| Abuse protection | Custom in-memory **rate limiter** |

## 🏗️ Architecture

```
Browser (index.html)
   │  fetches public Supabase config at load
   ▼
/api/config.js  ──►  rate-limited Vercel function
   │                 returns PUBLIC url + anon key only
   ▼
Supabase Postgres
   • trackers   → one row per user (caught fish + stats, stored as JSONB)
   • profiles   → username lookup for friend invites
   • crews      → shared leaderboards
   └─ Row Level Security enforces auth.uid() = user_id on every row
```

**Design decisions worth calling out:**

- **Security-first key handling.** Only the *public* Supabase anon key is ever sent to the browser (see [`api/config.js`](api/config.js)). The service-role key never leaves the server.
- **RLS as the source of truth.** Rather than trusting the client, every table enforces `auth.uid() = user_id` at the database layer ([`supabase/enable-rls.sql`](supabase/enable-rls.sql)).
- **Schema-as-code, safe to re-run.** Every migration checks before it creates, so running the setup twice never wipes data ([`supabase/schema.sql`](supabase/schema.sql)).
- **Rate limiting with a growth path.** A lightweight fixed-window limiter protects each endpoint; the code documents exactly how to swap it for Upstash Redis if region-wide limits are ever needed ([`lib/rate-limit.js`](lib/rate-limit.js)).

## 🚀 Local Development

```bash
# 1. Clone
git clone https://github.com/<your-username>/nc-fishing-tracker.git
cd nc-fishing-tracker

# 2. Install the Vercel CLI (for local serverless functions)
npm i -g vercel

# 3. Set environment variables (create a Supabase project first)
#    SUPABASE_URL       = https://xxxx.supabase.co
#    SUPABASE_ANON_KEY  = your public anon key
vercel env pull .env

# 4. Run locally
vercel dev
```

Then open http://localhost:3000.

### Database setup

Run these in the Supabase SQL Editor **in order**:

1. `supabase/schema.sql` — core tables + triggers
2. `supabase/profiles.sql` — usernames for friend lookup
3. `supabase/crews.sql` — shared leaderboards
4. `supabase/enable-rls.sql` — turn on Row Level Security

## 🔒 Security Notes

- Public anon key is the only credential exposed to the client — this is by design and safe under RLS.
- All data access is gated by per-user RLS policies.
- Serverless endpoints are rate-limited per IP (returns `429` with `Retry-After`).

## 📄 License

Released under the [MIT License](LICENSE).

---

Built by an angler, for anglers. 🐟
