import { copyFile, mkdir } from 'node:fs/promises';

const source = new URL('../fixtures/demo.json', import.meta.url);
const targetDir = new URL('../apps/fianakams/assets/fixtures/', import.meta.url);

await mkdir(targetDir, { recursive: true });
await copyFile(source, new URL('demo.json', targetDir));
console.log('fixtures/demo.json copié vers apps/fianakams/assets/fixtures/demo.json');
