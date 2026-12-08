// Vercel build step: writes dist/config.js from environment variables, copies static files.
// Plain HTML cannot read env vars at runtime, so this injects them at deploy time. Only PUBLIC values are used.
const fs = require('fs'), path = require('path');
const env = n => (process.env[n] || '').trim();
const url = env('SUPABASE_URL') || env('VITE_SUPABASE_URL') || env('NEXT_PUBLIC_SUPABASE_URL');
const key = env('SUPABASE_ANON_KEY') || env('VITE_SUPABASE_ANON_KEY') || env('SUPABASE_PUBLISHABLE_KEY') || env('NEXT_PUBLIC_SUPABASE_ANON_KEY');
const out = path.resolve(env('OUT_DIR') || 'dist');

const role = (() => { try { return JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString()).role; } catch (e) { return ''; } })();
if (role === 'service_role' || key.startsWith('sb_secret_')) {
  console.error('BUILD STOPPED: the configured key is a service-role/secret key. Use the anon / publishable key only.');
  process.exit(1);
}
if (!url || !key) console.warn('WARNING: SUPABASE_URL / SUPABASE_ANON_KEY not set. The site will show "Configuration Missing".');
else if (!/^https:\/\/[a-z0-9-]+\.supabase\.(co|in)$/i.test(url)) console.warn('WARNING: SUPABASE_URL does not look like https://<project>.supabase.co');

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
for (const f of ['index.html', 'manifest.json', 'sw.js', 'icon-192.png', 'icon-512.png']) fs.copyFileSync(f, path.join(out, f));
fs.writeFileSync(path.join(out, 'config.js'), 'window.TQ_CONFIG=' + JSON.stringify({ url, key }) + ';\n');
console.log('Built ' + out + (url && key ? ' (Supabase configured)' : ' (NO Supabase config)'));
