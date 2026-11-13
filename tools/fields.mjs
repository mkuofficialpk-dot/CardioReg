// Extracts the CardioReg field definitions from the tested v1 app so v2 uses the identical field list.
import fs from 'fs';
const src = fs.readFileSync('./cardioreg-v1/app.js', 'utf8');
const a = src.indexOf('const YN='), b = src.indexOf('const ALL=[]');
const code = src.slice(a, b) + '\nexport { SECTIONS };';
fs.writeFileSync('/tmp/sections.mjs', code);
const { SECTIONS } = await import('/tmp/sections.mjs');
const out = SECTIONS.map(s => ({ id: s.id, title: s.title, fields: s.fields.map(([k, label, type, opts, extra]) => ({ k, label, type,
  opts: type === 'l' ? null : opts || null, cols: type === 'l' ? opts.map(([k, label, type, o]) => ({ k, label, type, opts: o || null })) : null, help: extra?.help ? extra.help.replace(/<[^>]+>/g, '') : null })) }));
fs.writeFileSync('tools/fields.json', JSON.stringify(out, null, 1));
console.log(out.map(s => `${s.id}:${s.fields.length}`).join(' '), 'total', out.reduce((a, s) => a + s.fields.length, 0));
