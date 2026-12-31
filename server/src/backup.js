// Copia diaria de la base de datos, comprobada y comprimida. Se puede hacer con el servidor en marcha.
import { createReadStream, createWriteStream, mkdirSync, readdirSync, renameSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pipeline } from 'node:stream/promises';
import { createGzip } from 'node:zlib';

const KEEP = 14;
const folder = process.env.BACKUPS ?? 'backups';
const name = `mimemento-${new Date().toISOString().slice(0, 10)}.sqlite`;
const plain = join(folder, `.${name}`);

mkdirSync(folder, { recursive: true });
rmSync(plain, { force: true });
const database = new DatabaseSync(process.env.DATABASE ?? 'mimemento.sqlite');
database.prepare('VACUUM INTO ?').run(plain);
database.close();

const copy = new DatabaseSync(plain, { readOnly: true });
const [{ integrity_check: result }] = copy.prepare('PRAGMA integrity_check').all();
copy.close();
if (result !== 'ok') throw new Error(`La copia no está bien: ${result}`);

await pipeline(createReadStream(plain), createGzip(), createWriteStream(`${plain}.gz`, { mode: 0o600 }));
renameSync(`${plain}.gz`, join(folder, `${name}.gz`));
rmSync(plain);

const old = readdirSync(folder).filter((file) => /^mimemento-\d{4}-\d{2}-\d{2}\.sqlite\.gz$/.test(file)).sort().slice(0, -KEEP);
for (const file of old) rmSync(join(folder, file));
console.log(`Copia ${name}.gz hecha`);
