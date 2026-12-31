import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, sign, verify } from 'node:crypto';
import { after, before, test } from 'node:test';
import { createApp } from '../src/app.js';
import { Apple } from '../src/apple.js';
import { PAGE_SIZE, Store } from '../src/store.js';

const bundleID = 'com.albertoriano.mimemento';
const rsa = generateKeyPairSync('rsa', { modulusLength: 2048 });
const ec = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
const calls = [];
let clock = Date.UTC(2027, 0, 1);

function identityToken(sub, changes = {}, { key = rsa.privateKey, alg = 'RS256' } = {}) {
  const claims = {
    iss: 'https://appleid.apple.com', aud: bundleID, sub, exp: clock / 1000 + 600,
    nonce: createHash('sha256').update('nonce').digest('hex'), ...changes
  };
  const body = `${encode({ alg, kid: 'k1' })}.${encode(claims)}`;
  return `${body}.${sign('RSA-SHA256', Buffer.from(body), key).toString('base64url')}`;
}

const fakeFetch = async (url, options) => {
  calls.push({ url, body: options.body });
  if (url.endsWith('/auth/keys')) return Response.json({ keys: [{ ...rsa.publicKey.export({ format: 'jwk' }), kid: 'k1' }] });
  if (url.endsWith('/auth/token')) return Response.json({ refresh_token: `refresh-${options.body.get('code')}` });
  return new Response('');
};

const store = new Store(':memory:', () => clock);
const signing = { teamID: 'TEAM', keyID: 'KEY', privateKey: ec.privateKey.export({ type: 'pkcs8', format: 'pem' }) };
const app = createApp({ store, apple: new Apple({ bundleID, signing, fetch: fakeFetch, now: () => clock }), appID: `TEAM.${bundleID}` });
let base;
before(() => new Promise((done) => app.listen(0, '127.0.0.1', () => { base = `http://127.0.0.1:${app.address().port}`; done(); })));
after(() => { app.close(); app.closeAllConnections(); store.close(); });

async function call(method, path, token, body) {
  const response = await fetch(base + path, { method, headers: token ? { Authorization: `Bearer ${token}` } : {}, body: body && JSON.stringify(body) });
  return { status: response.status, ...(await response.json()) };
}

async function account(sub, name = sub) {
  const result = await call('POST', '/v1/auth/apple', null, { identityToken: identityToken(sub), nonce: 'nonce', authorizationCode: sub, name });
  assert.equal(result.status, 200);
  return result.token;
}

async function couple(a, b) {
  const [owner, guest] = [await account(a), await account(b)];
  const { code } = await call('POST', '/v1/invites', owner);
  const { pair } = await call('POST', `/v1/invites/${code}/accept`, guest);
  const sync = (token) => (cursor, saves = [], deletes = []) => call('POST', '/v1/pair/sync', token, { pair: pair.id, cursor, saves, deletes });
  return { owner, guest, pair, his: sync(owner), hers: sync(guest) };
}

const save = (name, item = 'x', { stamp = 1, version = null } = {}) => ({ name, item, stamp, version });

test('solo entra quien trae un permiso de Apple para esta app', async () => {
  const other = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const attempts = [
    identityToken('a', { aud: 'otra.app' }), identityToken('a', { iss: 'https://otro' }), identityToken('a', { exp: clock / 1000 - 1 }),
    identityToken('a', { nonce: 'otro' }), identityToken('a', {}, { key: other.privateKey }), identityToken('a', {}, { alg: 'none' }), 'a.b.c', 'nada'
  ];
  for (const token of attempts) {
    const result = await call('POST', '/v1/auth/apple', null, { identityToken: token, nonce: 'nonce' });
    assert.deepEqual([result.status, result.error], [401, 'bad_apple_token']);
  }
  assert.equal((await call('GET', '/v1/me')).status, 401);
  assert.equal((await call('GET', '/v1/me', 'inventado')).error, 'signed_out');
});

test('al volver a entrar es la misma cuenta y conserva el nombre', async () => {
  const first = await account('vuelve', 'Alberto');
  await call('PATCH', '/v1/me', first, { name: 'Alber' });
  const second = await account('vuelve', '');
  const [one, two] = [await call('GET', '/v1/me', first), await call('GET', '/v1/me', second)];
  assert.equal(one.id, two.id);
  assert.equal(two.name, 'Alber');
  await call('DELETE', '/v1/session', first);
  assert.equal((await call('GET', '/v1/me', first)).status, 401);
  assert.equal((await call('GET', '/v1/me', second)).status, 200);
});

test('la invitación sirve una vez, no para uno mismo, y caduca', async () => {
  const [owner, guest, third] = [await account('i1', 'Alberto'), await account('i2', 'Ana'), await account('i3')];
  const { code } = await call('POST', '/v1/invites', owner);
  assert.match(code, /^[2-9A-HJKMNP-Z]{8}$/);
  assert.equal((await call('POST', '/v1/invites', owner)).code, code);
  assert.equal((await call('GET', `/v1/invites/${code}`, owner)).error, 'own_invitation');
  assert.equal((await call('POST', `/v1/invites/${code}/accept`, owner)).error, 'own_invitation');
  assert.equal((await call('GET', `/v1/invites/${code.toLowerCase()}`, guest)).inviter, 'Alberto');
  assert.equal((await call('GET', `/v1/invites/${code}`)).status, 401);

  const { pair } = await call('POST', `/v1/invites/${code}/accept`, guest);
  assert.deepEqual([pair.role, pair.partnerName], ['guest', 'Alberto']);
  const me = await call('GET', '/v1/me', owner);
  assert.deepEqual(me.pair, { id: pair.id, role: 'owner', partnerName: 'Ana' });
  assert.equal((await call('POST', `/v1/invites/${code}/accept`, third)).error, 'no_invitation');
  assert.equal((await call('POST', '/v1/invites', owner)).error, 'already_paired');

  const late = await call('POST', '/v1/invites', third);
  assert.equal((await call('POST', `/v1/invites/${late.code}/accept`, guest)).error, 'already_paired');
  clock += 8 * 86_400_000;
  assert.equal((await call('POST', `/v1/invites/${late.code}/accept`, await account('i4'))).error, 'no_invitation');
});

test('lo que sube uno le llega al otro, y a él no se le repite', async () => {
  const { his, hers } = await couple('s1', 's2');
  const sent = await his(0, [save('title.1', 'peli'), save('member.owner', 'Alberto')]);
  assert.deepEqual(sent.saved, [{ name: 'title.1', version: 1 }, { name: 'member.owner', version: 2 }]);
  assert.deepEqual(sent.changes, []);
  const received = await hers(0);
  assert.deepEqual(received.changes.map(({ name, item }) => [name, item]), [['title.1', 'peli'], ['member.owner', 'Alberto']]);
  assert.deepEqual((await hers(received.cursor)).changes, []);

  await hers(received.cursor, [], ['title.1']);
  assert.deepEqual((await his(sent.cursor)).deleted, ['title.1']);
});

test('en la lista gana lo último, y lo quitado no vuelve solo', async () => {
  const { his, hers } = await couple('c1', 'c2');
  await his(0, [save('title.1', 'nueva', { stamp: 20 })]);
  const old = await hers(0, [save('title.1', 'vieja', { stamp: 10 })]);
  assert.deepEqual(old.conflicts, [{ name: 'title.1', item: 'nueva', version: 1 }]);
  assert.deepEqual((await hers(0, [save('title.1', 'última', { stamp: 30, version: 1 })])).saved, [{ name: 'title.1', version: 2 }]);
  await his(0, [], ['title.1']);
  assert.deepEqual((await hers(3, [save('title.1', 'cambiada', { stamp: 40, version: 2 })])).missing, ['title.1']);
  assert.equal((await hers(3, [save('title.1', 'otra vez', { stamp: 50 })])).saved.length, 1);
});

test('nadie escribe lo del otro ni entra en otra pareja', async () => {
  const one = await couple('p1', 'p2'), two = await couple('p3', 'p4');
  for (const name of ['member.owner', 'reading.owner.1', 'score.owner.1', 'cualquiera']) {
    assert.equal((await one.hers(0, [save(name)])).error, 'not_yours');
    assert.equal((await one.hers(0, [], [name])).error, 'not_yours');
  }
  await one.his(0, [save('title.1', 'privada')]);
  assert.equal((await two.his(0)).changes.length, 0);
  const foreign = await call('POST', '/v1/pair/sync', two.owner, { pair: one.pair.id, cursor: 0, saves: [], deletes: [] });
  assert.deepEqual([foreign.status, foreign.error], [410, 'no_pair']);
});

test('una tanda con algo ajeno no guarda nada', async () => {
  const { his, hers } = await couple('t1', 't2');
  assert.equal((await hers(0, [save('title.1'), save('member.owner')])).status, 403);
  assert.equal((await his(0)).changes.length, 0);
});

test('las bibliotecas grandes llegan por páginas y enteras', async () => {
  const { his, hers } = await couple('g1', 'g2');
  const total = PAGE_SIZE + 130;
  for (let start = 0; start < total; start += 100) {
    await his(0, Array.from({ length: Math.min(100, total - start) }, (_, i) => save(`reading.owner.${start + i}`)));
  }
  const names = new Set();
  let cursor = 0, more = true;
  while (more) {
    const page = await hers(cursor);
    page.changes.forEach(({ name }) => names.add(name));
    ({ cursor, more } = page);
  }
  assert.equal(names.size, total);
});

test('desvincular lo deshace para los dos y se puede volver a empezar', async () => {
  const { owner, guest, pair, his, hers } = await couple('d1', 'd2');
  await his(0, [save('title.1')]);
  await call('DELETE', '/v1/pair', guest);
  assert.equal((await his(0)).status, 410);
  assert.equal((await call('GET', '/v1/me', owner)).pair, null);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM records WHERE pair_id = ?').get(pair.id).n, 0);
  assert.equal((await hers(0)).status, 410);
  const { code } = await call('POST', '/v1/invites', guest);
  assert.notEqual((await call('POST', `/v1/invites/${code}/accept`, owner)).pair.id, pair.id);
});

test('eliminar la cuenta borra sus datos y revoca el permiso de Apple', async () => {
  const { owner, guest, pair, his } = await couple('e1', 'e2');
  await his(0, [save('title.1')]);
  calls.length = 0;
  assert.equal((await call('DELETE', '/v1/me', owner)).status, 200);
  assert.equal((await call('GET', '/v1/me', owner)).status, 401);
  assert.equal((await call('GET', '/v1/me', guest)).pair, null);
  const count = (table, column, value) => store.db.prepare(`SELECT count(*) AS n FROM ${table} WHERE ${column} = ?`).get(value).n;
  assert.deepEqual([count('users', 'apple_sub', 'e1'), count('records', 'pair_id', pair.id), count('pairs', 'id', pair.id)], [0, 0, 0]);

  const revoke = calls.find(({ url }) => url.endsWith('/auth/revoke'));
  assert.equal(revoke.body.get('token'), 'refresh-e1');
  const [head, claims, signature] = revoke.body.get('client_secret').split('.');
  assert.ok(verify('sha256', Buffer.from(`${head}.${claims}`), { key: ec.publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url')));
});

test('lo que llega mal se rechaza sin romper nada', async () => {
  const token = await account('m1');
  const raw = (body) => fetch(`${base}/v1/me`, { method: 'PATCH', headers: { Authorization: `Bearer ${token}` }, body });
  for (const body of ['{', '[]', 'null', '{}', '{"name":""}', '{"name":5}', JSON.stringify({ name: 'a'.repeat(61) })]) assert.equal((await raw(body)).status, 400);
  assert.equal((await raw('x'.repeat(2_100_000))).status, 413);
  assert.equal((await call('GET', '/v1/invites/%E0%A4%A', token)).status, 404);
  assert.equal((await call('GET', '/v1/__proto__', token)).status, 404);
  assert.equal((await call('GET', '/v1/me', token)).status, 200);
});

test('las páginas públicas', async () => {
  const get = async (path) => { const response = await fetch(base + path); return [response.status, await response.text()]; };
  assert.match((await get('/i/abcdefgh'))[1], /mimemento:\/\/i\/ABCDEFGH/);
  assert.equal((await get('/i/%3Cscript%3E'))[0], 404);
  assert.equal((await get('/privacidad'))[0], 200);
  assert.match((await get('/.well-known/apple-app-site-association'))[1], /TEAM\.com\.albertoriano\.mimemento/);
  assert.equal((await get('/health'))[1], 'ok');
});
