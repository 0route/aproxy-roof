// Тексты страницы: ключи не повторяются, ru и en совпадают, всё, что используется, есть
import { readFileSync } from 'fs';
const src = readFileSync(process.argv[2], 'utf8'), a = src.slice(src.indexOf('const TEXT = '), src.indexOf('\n};', src.indexOf('const TEXT = ')) + 3);
const bad = [], keys = [];
let i = a.indexOf('{'), stack = [], last = '';
for (; i < a.length; i++) {
	const c = a[i];
	if (c == "'" ) { let j = i + 1; while (a[j] != "'") j += a[j] == '\\' ? 2 : 1; last = a.slice(i + 1, j); i = j; continue; }
	if (c == '{') { stack.push(new Set()); continue; }
	if (c == '}') { stack.pop(); continue; }
	const m = /^[A-Za-z_]\w*(?=\s*:)/.exec(a.slice(i));
	if (m && /[\s,{]/.test(a[i - 1])) { const s = stack.at(-1); if (s.has(m[0])) bad.push('повтор: ' + m[0]); s.add(m[0]); i += m[0].length - 1; }
}
const T = new Function(a + '; return TEXT;')();
const walk = (x, p = '') => Object.entries(x).flatMap(([ k, v ]) => v && typeof v == 'object' && !Array.isArray(v) ? walk(v, p + k + '.') : [ p + k ]);
const [ ru, en ] = [ walk(T.ru), walk(T.en) ];
for (const k of ru) if (!en.includes(k)) bad.push('нет в en: ' + k);
for (const k of en) if (!ru.includes(k)) bad.push('нет в ru: ' + k);
for (const m of src.matchAll(/\bT\.([a-z_]+)/g)) if (!(m[1] in T.ru)) bad.push('нет текста: ' + m[1]);
// Заголовок окна одной строкой LuCI вставляет как HTML
for (const m of src.matchAll(/ui\.showModal\((?!T\.|\[)[^\n]*/g)) bad.push('заголовок не списком: ' + m[0]);
if (JSON.stringify(T).includes('—')) bad.push('длинное тире');
console.log(bad.length ? 'FAIL тексты страницы\n     ' + [ ...new Set(bad) ].join('\n     ') : 'ok   тексты страницы'); process.exit(bad.length ? 1 : 0);
