import { randomUUID } from 'node:crypto';
import { APIError } from './store.js';

const MAX_SHELF = 10_000;
const MAX_FOLLOWING = 1_000;
/** Solicitudes sin contestar: evita pedírselo a todo el mundo. */
const MAX_WAITING = 50;
const RESULTS = 20;
export const SHELF_PAGE = 500;
const RESERVED = new Set(['admin', 'administrador', 'apple', 'ayuda', 'mimemento', 'moderador', 'nosotros', 'oficial', 'root', 'soporte', 'support', 'trackaria']);

/** Sin mayúsculas ni tildes, para buscar por nombre. */
const fold = (text) => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();

/**
 * Amigos: el @usuario, a quién sigue cada uno y lo que enseña a quien le sigue.
 * Solo existe para quien crea un perfil. La estantería solo se guarda mientras haya alguien aceptado que pueda verla.
 */
export class Social {
  constructor(store) {
    this.store = store;
    store.db.exec(`
      CREATE TABLE IF NOT EXISTS profiles (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        username TEXT NOT NULL UNIQUE, name_key TEXT NOT NULL,
        shares_books INTEGER NOT NULL, shares_screen INTEGER NOT NULL,
        shelf TEXT, created_at INTEGER NOT NULL
      ) STRICT;
      CREATE TABLE IF NOT EXISTS follows (
        follower_id TEXT NOT NULL REFERENCES profiles(user_id) ON DELETE CASCADE,
        followed_id TEXT NOT NULL REFERENCES profiles(user_id) ON DELETE CASCADE,
        accepted INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
        PRIMARY KEY (follower_id, followed_id), CHECK (follower_id <> followed_id)
      ) STRICT;
      CREATE INDEX IF NOT EXISTS follows_followed ON follows(followed_id, accepted);
      CREATE TABLE IF NOT EXISTS blocks (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        blocked_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        PRIMARY KEY (user_id, blocked_id)
      ) STRICT;
      CREATE INDEX IF NOT EXISTS blocks_blocked ON blocks(blocked_id);
      CREATE TABLE IF NOT EXISTS shelf (
        user_id TEXT NOT NULL REFERENCES profiles(user_id) ON DELETE CASCADE,
        id TEXT NOT NULL, section TEXT NOT NULL CHECK (section IN ('books', 'screen')), item TEXT NOT NULL,
        PRIMARY KEY (user_id, id)
      ) STRICT;
    `);
  }

  sql(text) { return this.store.sql(text); }

  // Perfil

  profile(userID) {
    const row = this.sql('SELECT username, shares_books, shares_screen, shelf FROM profiles WHERE user_id = ?').get(userID);
    if (!row) return null;
    const count = this.sql('SELECT count(*) AS n FROM follows WHERE followed_id = ? AND accepted = ?');
    return {
      username: row.username, sharesBooks: !!row.shares_books, sharesScreen: !!row.shares_screen, shelf: row.shelf,
      followers: count.get(userID, 1).n, requests: count.get(userID, 0).n
    };
  }

  /** Crea el perfil o lo cambia. Lo que se deja de compartir se borra aquí mismo. */
  saveProfile(userID, { username, sharesBooks, sharesScreen }) {
    this.store.transaction(() => {
      const owner = this.sql('SELECT user_id FROM profiles WHERE username = ?').get(username);
      if (RESERVED.has(username) || (owner && owner.user_id !== userID)) throw new APIError(409, 'username_taken');
      const { name } = this.sql('SELECT name FROM users WHERE id = ?').get(userID);
      this.sql(`
        INSERT INTO profiles (user_id, username, name_key, shares_books, shares_screen, created_at) VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT (user_id) DO UPDATE SET username = excluded.username, shares_books = excluded.shares_books, shares_screen = excluded.shares_screen
      `).run(userID, username, fold(name), Number(sharesBooks), Number(sharesScreen), this.store.now());
      for (const [section, shared] of [['books', sharesBooks], ['screen', sharesScreen]]) {
        if (shared) continue;
        const { changes } = this.sql('DELETE FROM shelf WHERE user_id = ? AND section = ?').run(userID, section);
        if (changes) this.sql('UPDATE profiles SET shelf = ? WHERE user_id = ?').run(randomUUID(), userID);
      }
    });
  }

  renamed(userID, name) { this.sql('UPDATE profiles SET name_key = ? WHERE user_id = ?').run(fold(name), userID); }

  /** Con el perfil se van sus seguidores, a quién sigue y su estantería. Los bloqueos se quedan. */
  deleteProfile(userID) {
    this.store.transaction(() => {
      this.sql('DELETE FROM profiles WHERE user_id = ?').run(userID);
      this.clearUnseen();
    });
  }

  /** Lo que ya no puede ver nadie no se guarda. Dentro de la transacción que quita seguidores. */
  clearUnseen() {
    const unseen = 'user_id NOT IN (SELECT followed_id FROM follows WHERE accepted = 1)';
    this.sql(`DELETE FROM shelf WHERE ${unseen}`).run();
    this.sql(`UPDATE profiles SET shelf = NULL WHERE shelf IS NOT NULL AND ${unseen}`).run();
  }

  requireProfile(userID) {
    if (!this.sql('SELECT 1 FROM profiles WHERE user_id = ?').get(userID)) throw new APIError(409, 'no_profile');
  }

  // Gente

  /** `following` es lo mío hacia esa persona y `follower`, lo suyo hacia mí: `null`, «requested» o «accepted». */
  person(row, userID) {
    const state = (from, to) => {
      const follow = this.sql('SELECT accepted FROM follows WHERE follower_id = ? AND followed_id = ?').get(from, to);
      return follow ? (follow.accepted ? 'accepted' : 'requested') : null;
    };
    return { id: row.id, username: row.username, name: row.name, following: state(userID, row.id), follower: state(row.id, userID) };
  }

  isBlocked(a, b) {
    return !!this.sql('SELECT 1 FROM blocks WHERE (user_id = ? AND blocked_id = ?) OR (user_id = ? AND blocked_id = ?)').get(a, b, b, a);
  }

  /** Por el principio del @usuario o de alguna palabra del nombre. Quien te ha bloqueado no sale, y tú a él tampoco. */
  search(userID, query) {
    this.requireProfile(userID);
    const key = fold(query.replace(/^@/, ''));
    if (key.length < 2) return [];
    return this.sql(`
      SELECT u.id, u.name, p.username FROM profiles p JOIN users u ON u.id = p.user_id
      WHERE u.id <> $me AND (substr(p.username, 1, length($key)) = $key OR instr(' ' || p.name_key, ' ' || $key) > 0)
        AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.user_id = $me AND b.blocked_id = u.id) OR (b.user_id = u.id AND b.blocked_id = $me))
      ORDER BY p.username = $key DESC, substr(p.username, 1, length($key)) = $key DESC, p.username LIMIT ${RESULTS}
    `).all({ $me: userID, $key: key }).map((row) => this.person(row, userID));
  }

  people(userID) {
    this.requireProfile(userID);
    const list = (join, where) => this.sql(
      `SELECT u.id, u.name, p.username FROM follows f JOIN users u ON u.id = ${join} JOIN profiles p ON p.user_id = u.id WHERE ${where} ORDER BY p.username`
    ).all(userID).map((row) => this.person(row, userID));
    return {
      following: list('f.followed_id', 'f.follower_id = ?'),
      requests: list('f.follower_id', 'f.followed_id = ? AND f.accepted = 0'),
      followers: list('f.follower_id', 'f.followed_id = ? AND f.accepted = 1'),
      blocked: this.sql(`
        SELECT u.id, u.name, p.username FROM blocks b JOIN users u ON u.id = b.blocked_id LEFT JOIN profiles p ON p.user_id = u.id
        WHERE b.user_id = ? ORDER BY p.username`).all(userID).map((row) => ({ ...row, username: row.username ?? '', following: null, follower: null }))
    };
  }

  /** Pedir seguir a alguien. Hasta que acepta no se ve nada suyo. */
  follow(userID, otherID) {
    this.store.transaction(() => {
      this.requireProfile(userID);
      const exists = this.sql('SELECT 1 FROM profiles WHERE user_id = ?').get(otherID);
      if (!exists || otherID === userID || this.isBlocked(userID, otherID)) throw new APIError(404, 'no_person');
      const mine = this.sql('SELECT count(*) AS total, coalesce(sum(accepted = 0), 0) AS waiting FROM follows WHERE follower_id = ?').get(userID);
      const already = this.sql('SELECT 1 FROM follows WHERE follower_id = ? AND followed_id = ?').get(userID, otherID);
      if (!already && (mine.total >= MAX_FOLLOWING || mine.waiting >= MAX_WAITING)) throw new APIError(409, 'too_many_requests');
      this.sql('INSERT INTO follows (follower_id, followed_id, created_at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING').run(userID, otherID, this.store.now());
    });
  }

  accept(userID, followerID) {
    const { changes } = this.sql('UPDATE follows SET accepted = 1 WHERE follower_id = ? AND followed_id = ?').run(followerID, userID);
    if (!changes) throw new APIError(404, 'no_request');
  }

  /** Dejar de seguir, retirar la solicitud, rechazarla o quitar a un seguidor. */
  unfollow(followerID, followedID) {
    this.store.transaction(() => {
      this.sql('DELETE FROM follows WHERE follower_id = ? AND followed_id = ?').run(followerID, followedID);
      this.clearUnseen();
    });
  }

  block(userID, otherID) {
    this.store.transaction(() => {
      if (otherID === userID || !this.sql('SELECT 1 FROM users WHERE id = ?').get(otherID)) throw new APIError(404, 'no_person');
      this.sql('INSERT INTO blocks (user_id, blocked_id) VALUES (?, ?) ON CONFLICT DO NOTHING').run(userID, otherID);
      this.sql('DELETE FROM follows WHERE (follower_id = ? AND followed_id = ?) OR (follower_id = ? AND followed_id = ?)').run(userID, otherID, otherID, userID);
      this.clearUnseen();
    });
  }

  unblock(userID, otherID) { this.sql('DELETE FROM blocks WHERE user_id = ? AND blocked_id = ?').run(userID, otherID); }

  // Estantería

  /**
   * Guarda una tanda de cambios. `base` es la versión que tenía ese iPhone: si no es la de aquí, tiene que mandarlo todo otra vez con `reset`.
   * El servidor no mira dentro de `item`.
   */
  saveShelf(userID, { base, reset, saves, deletes }) {
    return this.store.transaction(() => {
      const profile = this.profile(userID);
      if (!profile) throw new APIError(409, 'no_profile');
      if (!profile.followers) throw new APIError(409, 'no_followers');
      if (reset) this.sql('DELETE FROM shelf WHERE user_id = ?').run(userID);
      else if (profile.shelf !== base) throw new APIError(409, 'stale_shelf');
      for (const { id, section, item } of saves) {
        if (!(section === 'books' ? profile.sharesBooks : profile.sharesScreen)) throw new APIError(409, 'stale_shelf');
        this.sql(`INSERT INTO shelf (user_id, id, section, item) VALUES (?, ?, ?, ?)
          ON CONFLICT (user_id, id) DO UPDATE SET section = excluded.section, item = excluded.item`).run(userID, id, section, item);
      }
      for (const id of deletes) this.sql('DELETE FROM shelf WHERE user_id = ? AND id = ?').run(userID, id);
      if (this.sql('SELECT count(*) AS n FROM shelf WHERE user_id = ?').get(userID).n > MAX_SHELF) throw new APIError(413, 'too_much');
      const shelf = randomUUID();
      this.sql('UPDATE profiles SET shelf = ? WHERE user_id = ?').run(shelf, userID);
      return { shelf };
    });
  }

  /** Lo que enseña alguien a quien sigues, por páginas. */
  shelf(userID, otherID, after) {
    const follow = this.sql('SELECT accepted FROM follows WHERE follower_id = ? AND followed_id = ?').get(userID, otherID);
    if (!follow?.accepted) throw new APIError(404, 'no_person');
    const { shares_books, shares_screen } = this.sql('SELECT shares_books, shares_screen FROM profiles WHERE user_id = ?').get(otherID);
    const rows = this.sql('SELECT id, item FROM shelf WHERE user_id = ? AND id > ? ORDER BY id LIMIT ?').all(otherID, after, SHELF_PAGE);
    return {
      sharesBooks: !!shares_books, sharesScreen: !!shares_screen,
      items: rows.map(({ item }) => item), next: rows.length === SHELF_PAGE ? rows.at(-1).id : null
    };
  }
}
