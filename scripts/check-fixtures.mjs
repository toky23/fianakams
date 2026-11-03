import { readFile } from 'node:fs/promises';

const source = new URL('../fixtures/demo.json', import.meta.url);
const copy = new URL('../apps/fianakams/assets/fixtures/demo.json', import.meta.url);

const [a, b] = await Promise.all([readFile(source), readFile(copy)]);
if (!a.equals(b)) {
  console.error(
    'apps/fianakams/assets/fixtures/demo.json diffère de fixtures/demo.json : exécuter `node scripts/sync-fixtures.mjs`.',
  );
  process.exit(1);
}
console.log('Fixtures Flutter synchronisées avec fixtures/demo.json.');
