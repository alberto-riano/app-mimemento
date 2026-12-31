import { readFileSync } from 'node:fs';
import { createApp } from './app.js';
import { Apple } from './apple.js';
import { Store } from './store.js';

const env = process.env;
const teamID = env.APPLE_TEAM_ID ?? '9F9T25YLFM';
const bundleID = env.APPLE_BUNDLE_ID ?? 'com.albertoriano.mimemento';
const signing = env.APPLE_KEY_FILE && env.APPLE_KEY_ID
  ? { teamID, keyID: env.APPLE_KEY_ID, privateKey: readFileSync(env.APPLE_KEY_FILE, 'utf8') }
  : null;

const store = new Store(env.DATABASE ?? 'mimemento.sqlite');
const app = createApp({ store, apple: new Apple({ bundleID, signing }), appID: `${teamID}.${bundleID}`, contact: env.CONTACT_EMAIL ?? '' });

store.prune();
setInterval(() => store.prune(), 86_400_000).unref();

app.listen(Number(env.PORT ?? 8377), '127.0.0.1', () => console.log(`MiMemento en el puerto ${app.address().port}`));

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => app.close(() => { store.close(); process.exit(0); }).closeIdleConnections());
}
