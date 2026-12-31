// Combines upstream/ (the artifact, unmodified) with app/ (the web shell) into dist/.
// Usage: node web/build.mjs
import { cpSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { applyPatches } from './patches.mjs';

const here = import.meta.dirname, dist = join(here, 'dist');
const read = path => readFileSync(join(here, path), 'utf8');
const listFiles = dir => readdirSync(dir, { recursive: true, withFileTypes: true })
  .filter(entry => entry.isFile())
  .map(entry => join(entry.parentPath, entry.name).slice(dir.length + 1))
  .sort();

const photos = listFiles(join(here, 'upstream')).filter(path => /\.jpe?g$/i.test(path));
if (photos.length) throw new Error(`Personal sample photos must not be published: ${photos.join(', ')}`);

rmSync(dist, { recursive: true, force: true });
cpSync(join(here, 'upstream'), dist, { recursive: true });
cpSync(join(here, 'app'), dist, { recursive: true, filter: path => !/(bridge\.js|english\.js|icons\.mjs|sw\.js)$/.test(path) });
cpSync(join(here, 'licenses'), join(dist, 'licenses'), { recursive: true });
cpSync(join(here, '../LICENSE'), join(dist, 'licenses/Darkbox.txt'));
writeFileSync(join(dist, 'index.html'), applyPatches(read('upstream/index.html')));

const files = listFiles(dist);
const hashes = Object.fromEntries(files.map(path =>
  [path, createHash('sha256').update(readFileSync(join(dist, path))).digest('hex')]));
writeFileSync(join(dist, 'sw.js'), read('app/sw.js').replace('/*FILES*/{}', () => JSON.stringify(hashes)));

console.log(`Built ${files.length} files from artifact version ${read('UPSTREAM_VERSION').trim()}`);
