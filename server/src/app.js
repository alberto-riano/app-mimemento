import { createServer } from 'node:http';
import { APIError } from './store.js';
import * as pages from './pages.js';

const MAX_BODY = 2_000_000;
const MAX_ITEM = 16_000;
const MAX_BATCH = 200;
const MAX_SHELF_ITEM = 2_000;
const CODE = /^[2-9A-HJKMNP-Z]{8}$/;
const USERNAME = /^[a-z][a-z0-9_]{2,19}$/;

const invalid = () => new APIError(400, 'bad_request');
const text = (value, max, { empty = false } = {}) => {
  if (typeof value !== 'string' || value.length > max || (!empty && !value.trim())) throw invalid();
  return value.trim();
};
const integer = (value) => {
  if (!Number.isSafeInteger(value) || value < 0) throw invalid();
  return value;
};
const list = (value) => {
  if (!Array.isArray(value) || value.length > MAX_BATCH) throw invalid();
  return value;
};
const boolean = (value) => {
  if (typeof value !== 'boolean') throw invalid();
  return value;
};
/** El nombre va tal cual: es la clave del registro. */
const recordName = (value) => {
  text(value, 300);
  return value;
};
const username = (value) => {
  const name = text(value, 50).replace(/^@/, '').toLowerCase();
  if (!USERNAME.test(name)) throw new APIError(400, 'bad_username');
  return name;
};
const inviteCode = (value) => {
  const code = value.toUpperCase();
  if (!CODE.test(code)) throw new APIError(404, 'no_invitation');
  return code;
};

async function readJSON(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > MAX_BODY) throw new APIError(413, 'too_much');
    chunks.push(chunk);
  }
  if (!size) return {};
  let body;
  try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { throw invalid(); }
  if (body === null || typeof body !== 'object' || Array.isArray(body)) throw invalid();
  return body;
}

export function createApp({ store, apple, appID, contact = '' }) {
  const association = JSON.stringify({ applinks: { details: [{ appIDs: [appID], components: [{ '/': '/i/*' }] }] } });

  const { social } = store;

  const user = (request) => {
    const token = /^Bearer (\S+)$/.exec(request.headers.authorization ?? '')?.[1];
    if (!token) throw new APIError(401, 'signed_out');
    return { token, id: store.authenticate(token) };
  };

  const api = {
    'POST /v1/auth/apple': async (request) => {
      const body = await readJSON(request);
      const sub = await apple.verify(text(body.identityToken, 5000), text(body.nonce, 200));
      const refresh = await apple.refreshToken(body.authorizationCode ? text(body.authorizationCode, 1000) : null);
      const { token, userID } = store.signIn(sub, text(body.name ?? '', 60, { empty: true }), refresh);
      return { token, me: store.me(userID) };
    },
    'DELETE /v1/session': (request) => {
      const { token } = user(request);
      store.signOut(token);
    },
    'GET /v1/me': (request) => store.me(user(request).id),
    'PATCH /v1/me': async (request) => {
      const { id } = user(request);
      store.rename(id, text((await readJSON(request)).name, 60));
      return store.me(id);
    },
    'DELETE /v1/me': async (request) => {
      const { id } = user(request);
      const refresh = store.appleRefresh(id);
      store.deleteUser(id);
      await apple.revoke(refresh);
    },
    'POST /v1/invites': (request) => store.invite(user(request).id),
    'DELETE /v1/invites': (request) => store.cancelInvite(user(request).id),
    'GET /v1/invites/:code': (request, code) => {
      const { id } = user(request);
      const invitation = store.invitation(inviteCode(code));
      if (invitation.user_id === id) throw new APIError(409, 'own_invitation');
      return { inviter: invitation.name };
    },
    'POST /v1/invites/:code/accept': (request, code) => {
      const { id } = user(request);
      store.accept(id, inviteCode(code));
      return store.me(id);
    },
    'DELETE /v1/pair': (request) => store.unlink(user(request).id),
    'POST /v1/pair/sync': async (request) => {
      const { id } = user(request);
      const body = await readJSON(request);
      const saves = list(body.saves).map((save) => ({
        name: recordName(save?.name),
        item: text(save.item, MAX_ITEM),
        stamp: integer(save.stamp),
        version: save.version == null ? null : integer(save.version)
      }));
      return store.sync(id, text(body.pair, 50), integer(body.cursor), saves, list(body.deletes).map(recordName));
    },

    'PUT /v1/profile': async (request) => {
      const { id } = user(request);
      const body = await readJSON(request);
      social.saveProfile(id, { username: username(body.username), sharesBooks: boolean(body.sharesBooks), sharesScreen: boolean(body.sharesScreen) });
      return store.me(id);
    },
    'DELETE /v1/profile': (request) => {
      const { id } = user(request);
      social.deleteProfile(id);
      return store.me(id);
    },
    // Con POST para que lo que se busca no quede en los registros.
    'POST /v1/search': async (request) => {
      const { id } = user(request);
      return { people: social.search(id, text((await readJSON(request)).query, 60)) };
    },
    'GET /v1/people': (request) => social.people(user(request).id),
    'PUT /v1/people/:id/follow': (request, other) => social.follow(user(request).id, other),
    'DELETE /v1/people/:id/follow': (request, other) => social.unfollow(user(request).id, other),
    'PUT /v1/people/:id/follower': (request, other) => social.accept(user(request).id, other),
    'DELETE /v1/people/:id/follower': (request, other) => social.unfollow(other, user(request).id),
    'PUT /v1/people/:id/block': (request, other) => social.block(user(request).id, other),
    'DELETE /v1/people/:id/block': (request, other) => social.unblock(user(request).id, other),
    'POST /v1/people/:id/shelf': async (request, other) => {
      const { id } = user(request);
      return social.shelf(id, other, text((await readJSON(request)).after ?? '', 50, { empty: true }));
    },
    'POST /v1/shelf': async (request) => {
      const { id } = user(request);
      const body = await readJSON(request);
      const saves = list(body.saves).map((save) => {
        if (save?.section !== 'books' && save?.section !== 'screen') throw invalid();
        return { id: text(save.id, 50), section: save.section, item: text(save.item, MAX_SHELF_ITEM) };
      });
      return social.saveShelf(id, { base: body.base ?? null, reset: boolean(body.reset), saves, deletes: list(body.deletes).map((name) => text(name, 50)) });
    }
  };

  /** Las rutas con un código o una persona dentro. */
  const route = (method, path) => {
    const code = /^\/v1\/invites\/([^/]+)(\/accept)?$/.exec(path);
    const person = /^\/v1\/people\/([0-9a-f-]{36})(\/[a-z]+)$/.exec(path);
    const key = code ? `${method} /v1/invites/:code${code[2] ?? ''}` : person ? `${method} /v1/people/:id${person[2]}` : `${method} ${path}`;
    return Object.hasOwn(api, key) ? { key, handler: api[key], code: (code ?? person)?.[1] } : null;
  };

  const web = (path) => {
    if (path === '/') return pages.home();
    if (path === '/privacidad') return pages.privacy(contact);
    const code = /^\/i\/([^/]+)$/.exec(path)?.[1]?.toUpperCase();
    return code && CODE.test(code) ? pages.invite(code) : null;
  };

  const send = (response, status, type, body) => {
    response.writeHead(status, {
      'Content-Type': type,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'"
    });
    response.end(body);
  };

  return createServer({ requestTimeout: 30_000 }, async (request, response) => {
    const path = request.url.split('?')[0];
    if (!path.startsWith('/v1/')) {
      if (request.method !== 'GET' && request.method !== 'HEAD') return send(response, 405, 'text/plain', '');
      if (path === '/health') return send(response, 200, 'text/plain', 'ok');
      if (path === '/.well-known/apple-app-site-association') return send(response, 200, 'application/json', association);
      const html = web(path);
      return send(response, html ? 200 : 404, 'text/html; charset=utf-8', html ?? pages.notFound());
    }
    const found = route(request.method, path);
    try {
      if (!found) throw new APIError(404, 'not_found');
      const result = await found.handler(request, found.code);
      send(response, 200, 'application/json', JSON.stringify(result ?? {}));
    } catch (error) {
      const known = error instanceof APIError;
      // Sin datos de nadie: solo la ruta y el fallo.
      if (!known) console.error(found?.key, error);
      if (!request.complete) response.setHeader('Connection', 'close');
      send(response, known ? error.status : 500, 'application/json', JSON.stringify({ error: known ? error.code : 'server_error' }));
    }
  });
}
