import { mkdtemp } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createLocalPrivateAttachmentStorage } from '../adapters/local-storage/private-attachment-storage.js';
import { createFixtureRepositories, loadFixtures } from '../adapters/memory/fixtures.js';
import { createApp } from '../app.js';
import { demoWeatherProvider } from '../modules/weather/demo-provider.js';
import { cachedWeatherProvider } from '../modules/weather/provider.js';
import { consoleJsonLogger } from '../shared/logger.js';
import { createLocalRequestListener, LOCAL_USER_HEADER } from './listener.js';

if (process.env.FIANAKAMS_MODE !== 'local') {
  console.error('Refus : ce serveur exige FIANAKAMS_MODE=local (données fictives uniquement).');
  process.exit(1);
}

const data = await loadFixtures();
const attachmentDir = await mkdtemp(path.join(tmpdir(), 'fianakams-local-attachments-'));
const attachmentStorage = await createLocalPrivateAttachmentStorage({
  rootDir: attachmentDir,
  host: '127.0.0.1',
});
const app = createApp({
  mode: 'local',
  repositories: createFixtureRepositories(data),
  weather: cachedWeatherProvider(demoWeatherProvider(data.weatherDemo), { timeoutMs: 5_000 }),
  attachments: attachmentStorage,
  logger: consoleJsonLogger,
});
const listener = createLocalRequestListener(app);
const port = Number(process.env.PORT ?? 3000);
const host = '127.0.0.1';

createServer((req, res) => void listener(req, res)).listen(port, host, () => {
  console.log(`API locale Fianakams (données fictives) : http://${host}:${port}/v1/health`);
  console.log(`Stockage privé local isolé : ${attachmentStorage.baseUrl}`);
  console.log(`Utilisateur fictif par défaut (${LOCAL_USER_HEADER}) : ${data.defaultUserId}`);
});
