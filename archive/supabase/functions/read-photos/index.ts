// CardioReg 2.0 — photo-reading function.
// The tablet sends photos of file pages; this function asks Claude to read them and returns clean field values.
// Photos are processed in memory only and never stored. The Claude API key stays here, never on the tablet.
import { SECTIONS, type Col, type Field } from './fields.ts';

const API_KEY = Deno.env.get('ANTHROPIC_API_KEY') ?? '';
const MODEL = Deno.env.get('CLAUDE_MODEL') ?? 'claude-sonnet-5-5';
const MAX_IMAGES = 6;

const FIELDS: Field[] = SECTIONS.flatMap((s) => s.fields).filter((f) => f.type !== 'c');
const BY_KEY: Record<string, Field> = Object.fromEntries(FIELDS.map((f) => [f.k, f]));

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

function mediaType(b64: string): string {
  if (b64.startsWith('iVBOR')) return 'image/png';
  if (b64.startsWith('UklGR')) return 'image/webp';
  if (b64.startsWith('R0lGOD')) return 'image/gif';
  return 'image/jpeg';
}

function buildPrompt(n: number): string {
  const T: Record<string, string> = { t: 'text', n: 'number', d: 'date YYYY-MM-DD', ta: 'free text (short)' };
  const lines = FIELDS.map((f) => {
    let expect = T[f.type] ?? 'text';
    if (f.type === 's') expect = 'one of: ' + (f.opts ?? []).join(' / ');
    if (f.type === 'l') {
      expect = 'list of row objects with keys: ' + (f.cols ?? []).map((c) =>
        c.k + (c.type === 's' ? ` (${(c.opts ?? []).join('/')})` : c.type === 'd' ? ' (YYYY-MM-DD)' : c.type === 'n' ? ' (number)' : '')).join(', ');
    }
    return `${f.k} | ${f.label} | ${expect}`;
  }).join('\n');
  return `You are a careful data-entry assistant for a cardiac surgery registry at a hospital in Pakistan.
The ${n} attached image(s) are photos of pages from ONE patient's hospital file — e.g. admission sheet, history, lab reports, echo or angiography reports, operation notes, perfusion chart, anaesthesia chart, ICU chart, INR / anticoagulation booklet, discharge summary. Writing may be handwritten or printed, English or Urdu, rotated or partly blurred.

Extract values for the registry fields listed below.
Rules:
- Fill a field ONLY when its value is actually written in the images. Never guess or infer from typical values. Omit anything not present.
- "one of" fields: reply with exactly one listed option. Map common abbreviations: DM on insulin -> Insulin; DM on tablets/OHA -> Oral; HTN -> hypertension Yes; SVD/DVD/TVD -> 1VD/2VD/3VD; LMS / left main stenosis -> left_main Yes; OPCAB -> Off-pump; MVR/AVR/DVR -> procedure_category Valve unless CABG is also done; ex-smoker -> Ex-smoker; RHD -> valve_etiology Rheumatic; HBsAg/anti-HCV reactive -> Positive. Put "No" for a Yes/No field only when the page explicitly says absent / negative / nil / not a known case of.
- intervention_weight follows EuroSCORE II: isolated CABG; single non-CABG major procedure (e.g. one valve); two procedures (e.g. CABG + valve, or MVR + AVR); three or more.
- Dates as YYYY-MM-DD (dates in Pakistan are usually written day/month/year). Numbers as plain numbers without units; convert height in feet/inches to cm and weight in lb to kg.
- If LVEF is given, also set lv_function from it. If a range like 35-40% is given for LVEF, use the midpoint.
- Graft lists: one row per graft. INR booklet: one row per INR test date.
- surgeon, assistant, entered_by: the person's name as written (e.g. "Dr Khan").
- Text fields: short and faithful to what is written.
- If a value is hard to read, give your best reading AND list its key in "uncertain".

Fields (key | label | expected value):
${lines}

Reply with only JSON in exactly this shape:
{"fields": {"mrn": "...", "age": 58, "graft_list": [{"conduit": "LIMA", "target": "LAD"}]}, "uncertain": ["key"], "notes": "one short line on anything important that did not fit any field, else empty"}`;
}

function normScalar(type: string, opts: string[] | null, v: unknown): unknown {
  if (v === null || v === undefined) return null;
  if (type === 'n') {
    const x = typeof v === 'number' ? v : parseFloat(String(v).replace(/[^0-9.\-]/g, ''));
    return Number.isFinite(x) ? x : null;
  }
  if (type === 'd') {
    const s = String(v).trim();
    if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return s;
    const m = s.match(/^(\d{1,2})[\/.\-](\d{1,2})[\/.\-](\d{2,4})$/);
    if (m) return `${m[3].length === 2 ? '20' + m[3] : m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`;
    return null;
  }
  if (type === 's') {
    const s = String(v).trim().toLowerCase();
    const list = opts ?? [];
    return list.find((o) => o.toLowerCase() === s || o.toLowerCase() === s.replace(/-/g, '–')) ??
      list.find((o) => s.length > 1 && o.toLowerCase().startsWith(s)) ?? null;
  }
  const s = String(v).trim();
  return s || null;
}

function normalize(raw: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(raw ?? {})) {
    const f = BY_KEY[k];
    if (!f) continue;
    if (f.type === 'l') {
      if (!Array.isArray(v)) continue;
      const rows = v.map((r) => {
        if (!r || typeof r !== 'object') return null;
        const o: Record<string, unknown> = {};
        for (const c of (f.cols ?? []) as Col[]) {
          const x = normScalar(c.type, c.opts, (r as Record<string, unknown>)[c.k]);
          if (x !== null) o[c.k] = x;
        }
        return Object.keys(o).length ? o : null;
      }).filter(Boolean);
      if (rows.length) out[k] = rows;
      continue;
    }
    const x = normScalar(f.type, f.opts, v);
    if (x !== null) out[k] = x;
  }
  const e = out['lvef'];
  if (typeof e === 'number' && !out['lv_function']) {
    out['lv_function'] = e > 50 ? 'Good (>50%)' : e > 30 ? 'Moderate (31-50%)' : e > 20 ? 'Poor (21-30%)' : 'Very poor (≤20%)';
  }
  return out;
}

function parseLoose(text: string): Record<string, unknown> | null {
  try { return JSON.parse(text); } catch { /* fall through */ }
  const fence = text.match(/```(?:json)?\s*([\s\S]*?)```/);
  if (fence) { try { return JSON.parse(fence[1]); } catch { /* fall through */ } }
  const i = text.indexOf('{'), j = text.lastIndexOf('}');
  if (i >= 0 && j > i) { try { return JSON.parse(text.slice(i, j + 1)); } catch { /* fall through */ } }
  return null;
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405);
  if (!API_KEY) return json({ error: 'not_configured', detail: 'ANTHROPIC_API_KEY is not set on the server.' }, 500);
  let images: string[];
  try {
    const body = await req.json();
    images = Array.isArray(body?.images) ? body.images.filter((x: unknown) => typeof x === 'string' && x.length > 100) : [];
  } catch {
    return json({ error: 'bad_request' }, 400);
  }
  if (!images.length) return json({ error: 'no_images' }, 400);
  if (images.length > MAX_IMAGES) return json({ error: 'too_many_images', max: MAX_IMAGES }, 400);

  const content = [
    ...images.map((data) => ({ type: 'image', source: { type: 'base64', media_type: mediaType(data), data } })),
    { type: 'text', text: buildPrompt(images.length) },
  ];
  const r = await fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-api-key': API_KEY, 'anthropic-version': '2023-06-01' },
    body: JSON.stringify({ model: MODEL, max_tokens: 8000, messages: [{ role: 'user', content }] }),
  });
  if (!r.ok) {
    const detail = (await r.text()).slice(0, 300);
    const code = r.status === 401 ? 'bad_api_key' : r.status === 429 || r.status === 529 ? 'busy' : 'claude_error';
    return json({ error: code, detail }, 502);
  }
  const out = await r.json();
  const text = (out.content ?? []).filter((c: { type: string }) => c.type === 'text').map((c: { text: string }) => c.text).join('');
  const parsed = parseLoose(text);
  if (!parsed) return json({ error: 'unreadable_reply' }, 502);
  const fields = normalize((parsed.fields ?? {}) as Record<string, unknown>);
  const uncertain = Array.isArray(parsed.uncertain) ? (parsed.uncertain as string[]).filter((k) => k in fields) : [];
  return json({ fields, uncertain, notes: typeof parsed.notes === 'string' ? parsed.notes : '', model: MODEL });
});
