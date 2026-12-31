// Checks that every text of the interface goes through `tr` and has an English translation.
// It cannot see whether a gap in the code is a number (%lld in the catalog) or a text (%@).
// Usage: node check-strings.js
const fs = require('fs');
const path = require('path');

const app = path.join(__dirname, '../Darkbox');
const catalog = JSON.parse(fs.readFileSync(path.join(app, 'Resources/Localizable.xcstrings'), 'utf8')).strings;
const isChinese = text => /[\u4e00-\u9fff]/.test(text);
/** `%lld`, `%2$@` and `\(…)` are all just a gap. */
const withGaps = text => text.replace(/%(\d+\$)?(@|lld)/g, '%_');

/** The string literals of a Swift file, also those inside of interpolations. */
function literals(source) {
  const found = [];
  let i = 0, line = 1;
  const code = isInterpolation => {
    for (let depth = 1; i < source.length; i++) {
      if (source.startsWith('//', i)) while (i < source.length && source[i] !== '\n') i++;
      if (source[i] === '\n') line++;
      if (source.startsWith('"""', i)) i = source.indexOf('"""', i + 3) + 3;       // the shader
      else if (source[i] === '"') string();
      if (isInterpolation && source[i] === '(') depth++;
      if (isInterpolation && source[i] === ')' && --depth === 0) return;
    }
  };
  const string = () => {
    const isTranslated = /\btr\($/.test(source.slice(0, i));
    let text = '';
    for (i++; source[i] !== '"'; i++) {
      if (source.startsWith('\\(', i)) {
        i += 2;
        code(true);
        text += '%_';
      } else if (source[i] === '\\') text += source[++i];
      else text += source[i];
    }
    found.push({ text, isTranslated, line });
  };
  code(false);
  return found;
}

const problems = [], used = new Set();
for (const file of fs.readdirSync(app, { recursive: true }).filter(name => name.endsWith('.swift'))) {
  const source = fs.readFileSync(path.join(app, file), 'utf8'), lines = source.split('\n');
  for (const { text, isTranslated, line } of literals(source)) {
    if (isTranslated) used.add(text);
    else if (isChinese(text) && !lines[line - 1].includes('// not translated')) problems.push(`${file}:${line}: not in tr(): ${text}`);
  }
}
const translated = new Set(Object.keys(catalog).filter(key => catalog[key].localizations?.en?.stringUnit.value).map(withGaps));
for (const text of used) if (!translated.has(text)) problems.push(`no English for: ${text}`);
for (const text of translated) if (!used.has(text)) problems.push(`no longer used: ${text}`);
const gaps = text => (text.match(/%(\d+\$)?(@|lld)/g) ?? []).join();
for (const key in catalog) {
  if (gaps(key) !== gaps(catalog[key].localizations?.en?.stringUnit.value ?? '')) problems.push(`other gaps in the English: ${key}`);
}
problems.forEach(problem => console.error(problem));
process.exitCode = problems.length ? 1 : 0;
