import { createHash, createPublicKey, sign, verify } from 'node:crypto';
import { APIError } from './store.js';

const ISSUER = 'https://appleid.apple.com';
const KEYS_TTL = 6 * 3_600_000;

const decode = (part) => JSON.parse(Buffer.from(part, 'base64url').toString('utf8'));
const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');

/** Lo que hace falta de «Iniciar sesión con Apple»: comprobar quién entra y avisar a Apple cuando se borra una cuenta. */
export class Apple {
  /** `signing` es la clave .p8 (`{ teamID, keyID, privateKey }`). Sin ella se puede entrar, pero no revocar el permiso al borrar la cuenta. */
  constructor({ bundleID, signing = null, fetch = globalThis.fetch, now = Date.now }) {
    Object.assign(this, { bundleID, signing, fetch, now });
    this.keys = new Map();
    this.keysAt = 0;
  }

  async key(kid) {
    const age = this.now() - this.keysAt;
    // Una clave desconocida puede ser nueva, pero no se pregunta a Apple más de una vez por minuto.
    if (age > KEYS_TTL || (!this.keys.has(kid) && age > 60_000)) {
      const response = await this.fetch(`${ISSUER}/auth/keys`, { signal: AbortSignal.timeout(8000) });
      if (!response.ok) throw new APIError(503, 'apple_unavailable');
      const { keys } = await response.json();
      this.keys = new Map(keys.map((jwk) => [jwk.kid, createPublicKey({ key: jwk, format: 'jwk' })]));
      this.keysAt = this.now();
    }
    return this.keys.get(kid);
  }

  /** Devuelve el identificador de la persona para esta app. No es su correo ni su Apple ID. */
  async verify(identityToken, nonce) {
    const denied = new APIError(401, 'bad_apple_token');
    let header, claims, parts;
    try {
      parts = identityToken.split('.');
      if (parts.length !== 3) throw denied;
      header = decode(parts[0]);
      claims = decode(parts[1]);
    } catch { throw denied; }
    if (header.alg !== 'RS256') throw denied;
    let key;
    try { key = await this.key(header.kid); } catch (error) {
      throw error instanceof APIError ? error : new APIError(503, 'apple_unavailable');
    }
    if (!key || !verify('RSA-SHA256', Buffer.from(`${parts[0]}.${parts[1]}`), key, Buffer.from(parts[2], 'base64url'))) throw denied;
    const expected = createHash('sha256').update(nonce).digest('hex');
    if (claims.iss !== ISSUER || claims.aud !== this.bundleID || !(claims.exp * 1000 > this.now())) throw denied;
    if (claims.nonce !== expected || typeof claims.sub !== 'string' || !claims.sub) throw denied;
    return claims.sub;
  }

  clientSecret() {
    const { teamID, keyID, privateKey } = this.signing;
    const now = Math.floor(this.now() / 1000);
    const body = `${encode({ alg: 'ES256', kid: keyID })}.${encode({ iss: teamID, iat: now, exp: now + 300, aud: ISSUER, sub: this.bundleID })}`;
    return `${body}.${sign('sha256', Buffer.from(body), { key: privateKey, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
  }

  async post(path, fields) {
    return this.fetch(`${ISSUER}${path}`, {
      method: 'POST',
      body: new URLSearchParams({ client_id: this.bundleID, client_secret: this.clientSecret(), ...fields }),
      signal: AbortSignal.timeout(8000)
    });
  }

  /** El permiso que luego se revoca al borrar la cuenta. Que falle no impide entrar. */
  async refreshToken(authorizationCode) {
    if (!this.signing || !authorizationCode) return null;
    try {
      const response = await this.post('/auth/token', { grant_type: 'authorization_code', code: authorizationCode });
      if (response.ok) return (await response.json()).refresh_token ?? null;
      console.error(`Apple no ha dado el permiso: ${response.status}`);
    } catch (error) { console.error(`Apple no ha dado el permiso: ${error.name}`); }
    return null;
  }

  async revoke(refreshToken) {
    if (!this.signing || !refreshToken) return;
    try {
      const response = await this.post('/auth/revoke', { token: refreshToken, token_type_hint: 'refresh_token' });
      if (!response.ok) console.error(`Apple no ha revocado el permiso: ${response.status}`);
    } catch (error) { console.error(`Apple no ha revocado el permiso: ${error.name}`); }
  }
}
