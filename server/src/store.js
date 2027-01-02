import { createHash, randomBytes, randomInt, randomUUID } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { Social } from './social.js';

const DAY = 86_400_000;
export const INVITE_DAYS = 7;
const SESSION_DAYS = 365;
/** Sin 0/O, 1/I/L: el código también se puede dictar. */
const ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
const CODE_LENGTH = 8;
export const PAGE_SIZE = 500;
const MAX_RECORDS = 20_000;

export class APIError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

const hash = (text) => createHash('sha256').update(text).digest('hex');

/**
 * Los datos. La biblioteca de cada uno no está aquí: solo la cuenta, con quién está vinculada y lo que comparten.
 * `users` no sabe nada de parejas ni de amigos, que van en `social.js`.
 */
export class Store {
  constructor(path, now = Date.now) {
    this.now = now;
    this.db = new DatabaseSync(path);
    this.db.exec(`
      PRAGMA journal_mode = WAL;
      PRAGMA synchronous = FULL;
      PRAGMA foreign_keys = ON;
      PRAGMA busy_timeout = 5000;
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY, apple_sub TEXT NOT NULL UNIQUE, name TEXT NOT NULL DEFAULT '', apple_refresh TEXT, created_at INTEGER NOT NULL
      ) STRICT;
      CREATE TABLE IF NOT EXISTS sessions (
        token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE, last_used_at INTEGER NOT NULL
      ) STRICT;
      CREATE INDEX IF NOT EXISTS sessions_user ON sessions(user_id);
      CREATE TABLE IF NOT EXISTS invites (
        code TEXT PRIMARY KEY, user_id TEXT NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE, expires_at INTEGER NOT NULL
      ) STRICT;
      CREATE TABLE IF NOT EXISTS pairs (id TEXT PRIMARY KEY, seq INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS pair_members (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        pair_id TEXT NOT NULL REFERENCES pairs(id) ON DELETE CASCADE,
        role TEXT NOT NULL CHECK (role IN ('owner', 'guest')),
        UNIQUE (pair_id, role)
      ) STRICT;
      CREATE TABLE IF NOT EXISTS records (
        pair_id TEXT NOT NULL REFERENCES pairs(id) ON DELETE CASCADE,
        name TEXT NOT NULL, item TEXT NOT NULL, stamp INTEGER NOT NULL, seq INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (pair_id, name)
      ) STRICT;
      CREATE INDEX IF NOT EXISTS records_seq ON records(pair_id, seq);
    `);
    this.statements = new Map();
    this.social = new Social(this);
  }

  sql(text) {
    if (!this.statements.has(text)) this.statements.set(text, this.db.prepare(text));
    return this.statements.get(text);
  }

  transaction(action) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const result = action();
      this.db.exec('COMMIT');
      return result;
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  close() { this.db.close(); }

  // Cuenta

  /** El nombre solo se guarda la primera vez: Apple no lo vuelve a dar y luego se cambia en la app. */
  signIn(appleSub, name, appleRefresh) {
    return this.transaction(() => {
      let user = this.sql('SELECT id FROM users WHERE apple_sub = ?').get(appleSub);
      if (!user) {
        user = { id: randomUUID() };
        this.sql('INSERT INTO users (id, apple_sub, name, created_at) VALUES (?, ?, ?, ?)').run(user.id, appleSub, name, this.now());
      } else if (name) {
        this.sql("UPDATE users SET name = ? WHERE id = ? AND name = ''").run(name, user.id);
      }
      if (appleRefresh) this.sql('UPDATE users SET apple_refresh = ? WHERE id = ?').run(appleRefresh, user.id);
      const token = randomBytes(32).toString('base64url');
      this.sql('INSERT INTO sessions (token_hash, user_id, last_used_at) VALUES (?, ?, ?)').run(hash(token), user.id, this.now());
      return { token, userID: user.id };
    });
  }

  authenticate(token) {
    const key = hash(token);
    const session = this.sql('SELECT user_id, last_used_at FROM sessions WHERE token_hash = ?').get(key);
    if (!session || session.last_used_at < this.now() - SESSION_DAYS * DAY) throw new APIError(401, 'signed_out');
    // Con apuntarlo una vez al día basta.
    if (session.last_used_at < this.now() - DAY) this.sql('UPDATE sessions SET last_used_at = ? WHERE token_hash = ?').run(this.now(), key);
    return session.user_id;
  }

  signOut(token) { this.sql('DELETE FROM sessions WHERE token_hash = ?').run(hash(token)); }

  me(userID) {
    const { name } = this.sql('SELECT name FROM users WHERE id = ?').get(userID);
    const profile = this.social.profile(userID);
    const member = this.membership(userID);
    if (!member) return { id: userID, name, pair: null, profile };
    const partner = this.sql(
      'SELECT u.name FROM pair_members m JOIN users u ON u.id = m.user_id WHERE m.pair_id = ? AND m.user_id <> ?'
    ).get(member.pair_id, userID);
    return { id: userID, name, pair: { id: member.pair_id, role: member.role, partnerName: partner?.name ?? '' }, profile };
  }

  rename(userID, name) {
    this.transaction(() => {
      this.sql('UPDATE users SET name = ? WHERE id = ?').run(name, userID);
      this.social.renamed(userID, name);
    });
  }

  appleRefresh(userID) { return this.sql('SELECT apple_refresh FROM users WHERE id = ?').get(userID)?.apple_refresh ?? null; }

  /** Borra la cuenta con su perfil y, si tenía pareja, lo que compartían. */
  deleteUser(userID) {
    this.transaction(() => {
      const member = this.membership(userID);
      if (member) this.sql('DELETE FROM pairs WHERE id = ?').run(member.pair_id);
      this.sql('DELETE FROM users WHERE id = ?').run(userID);
      this.social.clearUnseen();
    });
  }

  // Pareja

  membership(userID) { return this.sql('SELECT pair_id, role FROM pair_members WHERE user_id = ?').get(userID); }

  /** Mientras nadie la acepte ni caduque, siempre es la misma. */
  invite(userID) {
    return this.transaction(() => {
      if (this.membership(userID)) throw new APIError(409, 'already_paired');
      const current = this.sql('SELECT code, expires_at FROM invites WHERE user_id = ?').get(userID);
      if (current && current.expires_at > this.now() + DAY) return { code: current.code, expiresAt: current.expires_at };
      this.sql('DELETE FROM invites WHERE user_id = ?').run(userID);
      const code = Array.from({ length: CODE_LENGTH }, () => ALPHABET[randomInt(ALPHABET.length)]).join('');
      const expiresAt = this.now() + INVITE_DAYS * DAY;
      this.sql('INSERT INTO invites (code, user_id, expires_at) VALUES (?, ?, ?)').run(code, userID, expiresAt);
      return { code, expiresAt };
    });
  }

  cancelInvite(userID) { this.sql('DELETE FROM invites WHERE user_id = ?').run(userID); }

  invitation(code) {
    const invite = this.sql(
      'SELECT i.user_id, u.name FROM invites i JOIN users u ON u.id = i.user_id WHERE i.code = ? AND i.expires_at > ?'
    ).get(code, this.now());
    if (!invite) throw new APIError(404, 'no_invitation');
    return invite;
  }

  accept(userID, code) {
    this.transaction(() => {
      const invite = this.invitation(code);
      if (invite.user_id === userID) throw new APIError(409, 'own_invitation');
      if (this.membership(userID)) throw new APIError(409, 'already_paired');
      const id = randomUUID();
      this.sql('INSERT INTO pairs (id, created_at) VALUES (?, ?)').run(id, this.now());
      const join = this.sql('INSERT INTO pair_members (user_id, pair_id, role) VALUES (?, ?, ?)');
      join.run(invite.user_id, id, 'owner');
      join.run(userID, id, 'guest');
      this.sql('DELETE FROM invites WHERE user_id IN (?, ?)').run(invite.user_id, userID);
    });
  }

  /** Deshace la pareja para los dos. Las bibliotecas están en los iPhone y no cambian. */
  unlink(userID) {
    const member = this.membership(userID);
    if (member) this.sql('DELETE FROM pairs WHERE id = ?').run(member.pair_id);
  }

  // Lo que comparten

  /**
   * Guarda lo que trae un iPhone y devuelve lo que ha cambiado desde `cursor`. El servidor no mira dentro de `item`.
   * `version` es la última que tenía ese iPhone, o `null` si para él es nuevo.
   */
  sync(userID, pairID, cursor, saves, deletes) {
    return this.transaction(() => {
      const member = this.membership(userID);
      if (!member || member.pair_id !== pairID) throw new APIError(410, 'no_pair');
      let { seq } = this.sql('SELECT seq FROM pairs WHERE id = ?').get(pairID);
      const before = seq;
      const saved = [], conflicts = [], missing = [], own = new Set();
      const find = this.sql('SELECT item, stamp, seq, deleted FROM records WHERE pair_id = ? AND name = ?');
      const write = this.sql(`
        INSERT INTO records (pair_id, name, item, stamp, seq) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT (pair_id, name) DO UPDATE SET item = excluded.item, stamp = excluded.stamp, seq = excluded.seq, deleted = 0`);

      for (const { name, item, stamp, version } of saves) {
        requireOwn(name, member.role);
        const row = find.get(pairID, name);
        if (!row || row.deleted) {
          // Lo tenía y ya no está: la otra persona lo ha quitado.
          if (version !== null) { missing.push(name); continue; }
        } else if (row.stamp > stamp) {
          conflicts.push({ name, item: row.item, version: row.seq });
          continue;
        } else if (row.item === item) {
          saved.push({ name, version: row.seq });
          continue;
        }
        seq += 1;
        write.run(pairID, name, item, stamp, seq);
        saved.push({ name, version: seq });
        own.add(name);
      }

      for (const name of deletes) {
        requireOwn(name, member.role);
        const row = find.get(pairID, name);
        if (!row || row.deleted) continue;
        seq += 1;
        this.sql("UPDATE records SET item = '', stamp = 0, deleted = 1, seq = ? WHERE pair_id = ? AND name = ?").run(seq, pairID, name);
        own.add(name);
      }

      if (seq !== before) {
        const { count } = this.sql('SELECT count(*) AS count FROM records WHERE pair_id = ?').get(pairID);
        if (count > MAX_RECORDS) throw new APIError(413, 'too_much');
        this.sql('UPDATE pairs SET seq = ? WHERE id = ?').run(seq, pairID);
      }

      const rows = this.sql('SELECT name, item, seq, deleted FROM records WHERE pair_id = ? AND seq > ? ORDER BY seq LIMIT ?')
        .all(pairID, cursor, PAGE_SIZE);
      const more = rows.length === PAGE_SIZE;
      const news = rows.filter((row) => !own.has(row.name));
      return {
        saved, conflicts, missing,
        changes: news.filter((row) => !row.deleted).map((row) => ({ name: row.name, item: row.item, version: row.seq })),
        deleted: news.filter((row) => row.deleted).map((row) => row.name),
        cursor: more ? rows.at(-1).seq : seq,
        more
      };
    });
  }

  // Mantenimiento

  prune() {
    this.sql('DELETE FROM sessions WHERE last_used_at < ?').run(this.now() - SESSION_DAYS * DAY);
    this.sql('DELETE FROM invites WHERE expires_at < ?').run(this.now());
  }
}

/** Los pendientes son de los dos; los libros, las notas y el nombre, de cada uno. */
function requireOwn(name, role) {
  if (name.startsWith('title.')) return;
  if (name === `member.${role}` || name.startsWith(`reading.${role}.`) || name.startsWith(`score.${role}.`)) return;
  throw new APIError(403, 'not_yours');
}
