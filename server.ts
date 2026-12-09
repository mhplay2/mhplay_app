import Database from 'better-sqlite3';
import crypto from 'node:crypto';
import dns from 'node:dns/promises';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import dotenv from 'dotenv';
import express from 'express';
import type {NextFunction, Request, Response} from 'express';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  DEFAULT_LOTTERY_PRODUCTS,
  EXTENDED_77_ANIMALITOS,
  STANDARD_38_ANIMALITOS,
  normalizeAnimalNumber,
  type AnimalitoEntry,
  type ApiProviderType,
  type ExtractedDrawItem,
  type HierarchyNode,
  type Role,
  type TicketStatus,
} from './src/shared/animalitos.ts';
import {
  DEFAULT_DUAL_SYNC_ENDPOINTS,
  fetchExternalDrawSource,
  getCaracasTodayISO,
  reconcileExtractedDraws,
} from './src/shared/resultsParser.ts';

dotenv.config();

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT || 3000);
const DATA_DIR = path.resolve(__dirname, 'data');
fs.mkdirSync(DATA_DIR, {recursive: true});

const DB_PATH = path.join(DATA_DIR, 'lotobanca.db');
const db = new Database(DB_PATH);
db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');

// ============================================================================
// Database Schema (100% Free Local SQLite — Zero Cloud Billing)
// ============================================================================
db.exec(`
  CREATE TABLE IF NOT EXISTS nodes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('superbanca', 'banca', 'listero', 'agencia')),
    parent_id INTEGER REFERENCES nodes(id) ON DELETE RESTRICT,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    commission_pct REAL NOT NULL DEFAULT 0,
    max_bet_limit REAL NOT NULL DEFAULT 10000,
    active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    node_id INTEGER NOT NULL REFERENCES nodes(id) ON DELETE CASCADE,
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    payout_multiplier REAL NOT NULL DEFAULT 30,
    animal_set TEXT NOT NULL DEFAULT 'standard_38',
    animals_json TEXT NOT NULL,
    draw_times_json TEXT NOT NULL,
    close_minutes_before INTEGER NOT NULL DEFAULT 5,
    min_bet REAL NOT NULL DEFAULT 1,
    max_bet REAL NOT NULL DEFAULT 5000,
    currency TEXT NOT NULL DEFAULT 'Bs.',
    active INTEGER NOT NULL DEFAULT 1,
    is_default INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS tickets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    serial TEXT NOT NULL UNIQUE,
    verification_code TEXT NOT NULL,
    agency_id INTEGER NOT NULL REFERENCES nodes(id),
    listero_id INTEGER REFERENCES nodes(id),
    banca_id INTEGER REFERENCES nodes(id),
    sold_by_user_id INTEGER NOT NULL REFERENCES nodes(id),
    currency TEXT NOT NULL DEFAULT 'Bs.',
    total_amount REAL NOT NULL,
    total_prize REAL NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'pendiente' CHECK (status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado')),
    paid_at TEXT,
    paid_by_user_id INTEGER REFERENCES nodes(id),
    voided_at TEXT,
    void_reason TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS ticket_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    ticket_id INTEGER NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
    product_id INTEGER NOT NULL REFERENCES products(id),
    draw_date TEXT NOT NULL,
    draw_time TEXT NOT NULL,
    animal_number TEXT NOT NULL,
    animal_name TEXT NOT NULL,
    amount REAL NOT NULL,
    payout_multiplier REAL NOT NULL,
    potential_prize REAL NOT NULL,
    is_winner INTEGER NOT NULL DEFAULT 0,
    prize_amount REAL NOT NULL DEFAULT 0,
    evaluated INTEGER NOT NULL DEFAULT 0
  );

  CREATE TABLE IF NOT EXISTS draws (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    product_id INTEGER NOT NULL REFERENCES products(id),
    draw_date TEXT NOT NULL,
    draw_time TEXT NOT NULL,
    winning_number TEXT NOT NULL,
    winning_animal TEXT NOT NULL,
    winning_tickets_count INTEGER NOT NULL DEFAULT 0,
    total_payout REAL NOT NULL DEFAULT 0,
    published_by_user_id INTEGER NOT NULL REFERENCES nodes(id),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(product_id, draw_date, draw_time)
  );

  CREATE TABLE IF NOT EXISTS printer_settings (
    node_id INTEGER PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,
    paper_width TEXT NOT NULL DEFAULT '58mm' CHECK (paper_width IN ('58mm', '80mm')),
    header_title TEXT NOT NULL DEFAULT 'MHPLAY',
    header_subtitle TEXT NOT NULL DEFAULT 'Taquilla Oficial de Animalitos',
    footer_note TEXT NOT NULL DEFAULT 'Conserve su ticket. Valido por 3 dias.',
    auto_print INTEGER NOT NULL DEFAULT 1,
    show_qr INTEGER NOT NULL DEFAULT 1,
    copies INTEGER NOT NULL DEFAULT 1
  );

  CREATE INDEX IF NOT EXISTS idx_tickets_agency ON tickets(agency_id);
  CREATE INDEX IF NOT EXISTS idx_tickets_status ON tickets(status);
  CREATE INDEX IF NOT EXISTS idx_tickets_created ON tickets(created_at);
  CREATE INDEX IF NOT EXISTS idx_ticket_items_lookup ON ticket_items(product_id, draw_date, draw_time);
  CREATE INDEX IF NOT EXISTS idx_ticket_items_ticket ON ticket_items(ticket_id);
`);

// Idempotent fiscal columns on SQLite nodes table
const existingNodeCols = new Set(
  (db.prepare(`PRAGMA table_info(nodes)`).all() as {name: string}[]).map((c) => c.name)
);
for (const col of ['razon_social', 'rif', 'direccion_fiscal', 'telefono_contacto']) {
  if (!existingNodeCols.has(col)) {
    db.exec(`ALTER TABLE nodes ADD COLUMN ${col} TEXT DEFAULT NULL`);
  }
}

// ============================================================================
// Seed Default 6 Venezuelan Animalitos Products (Idempotent)
// ============================================================================
const insertDefaultProduct = db.prepare(`
  INSERT OR IGNORE INTO products
    (code, name, payout_multiplier, animal_set, animals_json, draw_times_json, close_minutes_before, min_bet, max_bet, currency, active, is_default)
  VALUES
    (?, ?, ?, ?, ?, ?, 5, 1, 5000, 'Bs.', 1, 1)
`);

for (const seed of DEFAULT_LOTTERY_PRODUCTS) {
  const animals =
    seed.animal_set === 'extended_77' ? EXTENDED_77_ANIMALITOS : STANDARD_38_ANIMALITOS;
  insertDefaultProduct.run(
    seed.code,
    seed.name,
    seed.payout_multiplier,
    seed.animal_set,
    JSON.stringify(animals),
    JSON.stringify(seed.draw_times)
  );
}

// ============================================================================
// Crypto & Auth Helpers
// ============================================================================
function hashPassword(password: string): string {
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${derived}`;
}

function verifyPassword(password: string, storedHash: string): boolean {
  const parts = storedHash.split(':');
  if (parts.length !== 2) return false;
  const [salt, keyHex] = parts;
  if (!salt || !keyHex) return false;
  const keyBuf = Buffer.from(keyHex, 'hex');
  const derivedBuf = crypto.scryptSync(password, salt, 64);
  if (keyBuf.length !== derivedBuf.length) return false;
  return crypto.timingSafeEqual(keyBuf, derivedBuf);
}

function timingSafeCompareText(a: string, b: string): boolean {
  const ha = crypto.createHash('sha256').update(a).digest();
  const hb = crypto.createHash('sha256').update(b).digest();
  return crypto.timingSafeEqual(ha, hb);
}

function hashSessionToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

function createSession(nodeId: number): string {
  const rawToken = crypto.randomBytes(32).toString('hex');
  const tokenHash = hashSessionToken(rawToken);
  const expiresAt = new Date(Date.now() + 1000 * 60 * 60 * 16).toISOString(); // 16 hours shift
  db.prepare(`DELETE FROM sessions WHERE expires_at < datetime('now')`).run();
  db.prepare(`INSERT INTO sessions (token_hash, node_id, expires_at) VALUES (?, ?, ?)`).run(
    tokenHash,
    nodeId,
    expiresAt
  );
  return rawToken;
}

interface AuthedNode {
  id: number;
  code: string;
  name: string;
  role: Role;
  parent_id: number | null;
  username: string;
  commission_pct: number;
  max_bet_limit: number;
  active: number;
  razon_social?: string | null;
  rif?: string | null;
  direccion_fiscal?: string | null;
  telefono_contacto?: string | null;
  created_at: string;
}

interface AuthedRequest extends Request {
  userNode?: AuthedNode;
  sessionTokenHash?: string;
}

function requireAuth(req: AuthedRequest, res: Response, next: NextFunction): void {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    res.status(401).json({error: 'Sesión no autenticada.'});
    return;
  }
  const token = header.slice(7).trim();
  if (!token) {
    res.status(401).json({error: 'Token inválido.'});
    return;
  }
  const tokenHash = hashSessionToken(token);
  const row = db
    .prepare(
      `SELECT n.id, n.code, n.name, n.role, n.parent_id, n.username, n.commission_pct, n.max_bet_limit, n.active,
              n.razon_social, n.rif, n.direccion_fiscal, n.telefono_contacto, n.created_at
       FROM sessions s
       JOIN nodes n ON n.id = s.node_id
       WHERE s.token_hash = ? AND s.expires_at > ?`
    )
    .get(tokenHash, new Date().toISOString()) as AuthedNode | undefined;

  if (!row || row.active !== 1) {
    res.status(401).json({error: 'Sesión expirada o usuario inactivo.'});
    return;
  }
  req.userNode = row;
  req.sessionTokenHash = tokenHash;
  next();
}

function getSubtreeNodeIds(rootId: number): number[] {
  const rows = db
    .prepare(
      `WITH RECURSIVE tree(id) AS (
        SELECT id FROM nodes WHERE id = ?
        UNION ALL
        SELECT n.id FROM nodes n JOIN tree t ON n.parent_id = t.id
      )
      SELECT id FROM tree`
    )
    .all(rootId) as {id: number}[];
  return rows.map((r) => r.id);
}

function getAgencyAncestors(agencyId: number): {listeroId: number | null; bancaId: number | null} {
  let listeroId: number | null = null;
  let bancaId: number | null = null;
  let currentId: number | null = agencyId;
  const stmt = db.prepare(`SELECT id, role, parent_id FROM nodes WHERE id = ?`);

  for (let depth = 0; depth < 6 && currentId !== null; depth++) {
    const node = stmt.get(currentId) as {id: number; role: Role; parent_id: number | null} | undefined;
    if (!node) break;
    if (node.role === 'listero') listeroId = node.id;
    if (node.role === 'banca') bancaId = node.id;
    currentId = node.parent_id;
  }
  return {listeroId, bancaId};
}

function isValidRoleChild(parentRole: Role, childRole: Role): boolean {
  if (childRole === 'banca') return parentRole === 'superbanca';
  if (childRole === 'listero') return parentRole === 'banca';
  if (childRole === 'agencia') return parentRole === 'listero';
  return false;
}

function generateNodeCode(role: Role): string {
  const prefixMap: Record<Role, string> = {
    ROLE_MASTER_ADMIN: 'MST',
    ROLE_SUPERBANCA_MAESTRA: 'SBM',
    superbanca: 'SB',
    banca: 'BN',
    listero: 'LS',
    agencia: 'AG',
  };
  const countRow = db.prepare(`SELECT COUNT(*) as c FROM nodes WHERE role = ?`).get(role) as {c: number};
  const nextNum = countRow.c + 1;
  const padded = String(nextNum).padStart(role === 'agencia' ? 3 : 2, '0');
  let candidate = `${prefixMap[role]}-${padded}`;
  const existsStmt = db.prepare(`SELECT 1 FROM nodes WHERE code = ?`);
  let bump = 0;
  while (existsStmt.get(candidate)) {
    bump += 1;
    candidate = `${prefixMap[role]}-${String(nextNum + bump).padStart(3, '0')}`;
  }
  return candidate;
}

function generateTicketSerial(): {serial: string; verificationCode: string} {
  const now = new Date();
  const ymd = `${String(now.getFullYear()).slice(-2)}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}`;
  const rand = crypto.randomInt(100000, 999999);
  const serial = `TK-${ymd}-${rand}`;
  const verificationCode = String(crypto.randomInt(100000, 999999));
  return {serial, verificationCode};
}

interface RawProductRow {
  id: number;
  code: string;
  name: string;
  payout_multiplier: number;
  animal_set: 'standard_38' | 'extended_77' | 'custom';
  animals_json: string;
  draw_times_json: string;
  close_minutes_before: number;
  min_bet: number;
  max_bet: number;
  currency: string;
  active: number;
  is_default: number;
  created_at: string;
}

function hydrateProduct(row: RawProductRow) {
  let animals: AnimalitoEntry[] = [];
  let draw_times: string[] = [];
  try {
    animals = JSON.parse(row.animals_json) as AnimalitoEntry[];
  } catch {
    animals = STANDARD_38_ANIMALITOS;
  }
  try {
    draw_times = JSON.parse(row.draw_times_json) as string[];
  } catch {
    draw_times = [];
  }
  return {
    id: row.id,
    code: row.code,
    name: row.name,
    payout_multiplier: row.payout_multiplier,
    animal_set: row.animal_set,
    animals,
    draw_times,
    close_minutes_before: row.close_minutes_before,
    min_bet: row.min_bet,
    max_bet: row.max_bet,
    currency: row.currency,
    active: row.active,
    is_default: row.is_default,
    created_at: row.created_at,
  };
}

function fetchHydratedTickets(ticketRows: Record<string, unknown>[]) {
  if (ticketRows.length === 0) return [];
  const ids = ticketRows.map((t) => Number(t.id));
  const placeholders = ids.map(() => '?').join(',');
  const items = db
    .prepare(
      `SELECT ti.*, p.name AS product_name, p.code AS product_code
       FROM ticket_items ti
       JOIN products p ON p.id = ti.product_id
       WHERE ti.ticket_id IN (${placeholders})
       ORDER BY ti.id ASC`
    )
    .all(...ids) as Record<string, unknown>[];

  const byTicket = new Map<number, Record<string, unknown>[]>();
  for (const item of items) {
    const tid = Number(item.ticket_id);
    const list = byTicket.get(tid) ?? [];
    list.push(item);
    byTicket.set(tid, list);
  }

  return ticketRows.map((row) => ({
    ...row,
    items: byTicket.get(Number(row.id)) ?? [],
  }));
}

// ============================================================================
// Express App & API Routes
// ============================================================================
const app = express();
app.use(express.json({limit: '1mb'}));

app.get('/api/health', (_req, res) => {
  res.json({ok: true, database: 'sqlite-local-free'});
});

// ---- Auth Status & First-Run Setup ----
app.get('/api/auth/status', (_req, res) => {
  const row = db.prepare(`SELECT COUNT(*) AS count FROM nodes WHERE role = 'superbanca'`).get() as {
    count: number;
  };
  const hasEnvPasscode = Boolean(process.env.SUPERBANCA_PASSCODE && process.env.SUPERBANCA_PASSCODE.trim().length >= 4);
  res.json({
    needsSetup: row.count === 0,
    hasEnvPasscode,
  });
});

app.post('/api/auth/setup', (req, res) => {
  const existing = db.prepare(`SELECT COUNT(*) AS count FROM nodes WHERE role = 'superbanca'`).get() as {
    count: number;
  };
  if (existing.count > 0) {
    res.status(409).json({error: 'La Superbanca ya fue configurada. Inicia sesión con tus credenciales.'});
    return;
  }

  const superbancaName = String(req.body?.superbancaName ?? 'Superbanca Principal').trim().slice(0, 80);
  const username = String(req.body?.username ?? 'superbanca').trim().toLowerCase().slice(0, 40);
  const password = String(req.body?.password ?? '');
  const seedStarterNetwork = Boolean(req.body?.seedStarterNetwork ?? true);

  if (!/^[a-z0-9._-]{3,40}$/.test(username)) {
    res.status(400).json({error: 'El usuario debe tener entre 3 y 40 caracteres alfanuméricos.'});
    return;
  }
  if (password.length < 6 || password.length > 100) {
    res.status(400).json({error: 'La contraseña debe tener entre 6 y 100 caracteres.'});
    return;
  }

  const setupTx = db.transaction(() => {
    const sbHash = hashPassword(password);
    const sbResult = db
      .prepare(
        `INSERT INTO nodes (code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active)
         VALUES ('SB-01', ?, 'superbanca', NULL, ?, ?, 0, 50000, 1)`
      )
      .run(superbancaName || 'Superbanca Principal', username, sbHash);
    const sbId = Number(sbResult.lastInsertRowid);

    db.prepare(
      `INSERT OR IGNORE INTO printer_settings (node_id, header_title, header_subtitle)
       VALUES (?, ?, 'Taquilla Oficial de Animalitos')`
    ).run(sbId, superbancaName.toUpperCase());

    if (seedStarterNetwork) {
      const bancaRes = db
        .prepare(
          `INSERT INTO nodes (code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active)
           VALUES ('BN-01', 'Banca Central', 'banca', ?, 'banca1', ?, 10, 20000, 1)`
        )
        .run(sbId, hashPassword(password));
      const bancaId = Number(bancaRes.lastInsertRowid);

      const listeroRes = db
        .prepare(
          `INSERT INTO nodes (code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active)
           VALUES ('LS-01', 'Listero Zona Norte', 'listero', ?, 'listero1', ?, 5, 10000, 1)`
        )
        .run(bancaId, hashPassword(password));
      const listeroId = Number(listeroRes.lastInsertRowid);

      const agRes = db
        .prepare(
          `INSERT INTO nodes (code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active)
           VALUES ('AG-001', 'Taquilla 01 - Centro', 'agencia', ?, 'agencia1', ?, 15, 5000, 1)`
        )
        .run(listeroId, hashPassword(password));
      const agId = Number(agRes.lastInsertRowid);

      db.prepare(
        `INSERT OR IGNORE INTO printer_settings (node_id, header_title, header_subtitle)
         VALUES (?, 'TAQUILLA 01 - CENTRO', 'Banca Central · Animalitos Online')`
      ).run(agId);
    }

    return sbId;
  });

  try {
    const sbId = setupTx();
    const token = createSession(sbId);
    const userNode = db
      .prepare(
        `SELECT id, code, name, role, parent_id, username, commission_pct, max_bet_limit, active, created_at
         FROM nodes WHERE id = ?`
      )
      .get(sbId);
    res.status(201).json({token, user: userNode});
  } catch (err) {
    res.status(500).json({error: err instanceof Error ? err.message : 'Error al configurar la Superbanca.'});
  }
});

app.post('/api/auth/login', (req, res) => {
  const rawUsername = String(req.body?.username ?? '').trim().toLowerCase();
  const isRootPrefix = rawUsername.startsWith('root@');
  const username = isRootPrefix ? rawUsername.slice(5) : rawUsername;
  const password = String(req.body?.password ?? '');
  const portal = req.body?.portal === 'taquilla' ? 'taquilla' : req.body?.portal === 'banca' ? 'banca' : null;
  if (!rawUsername || !password) {
    res.status(400).json({error: 'Ingresa usuario y contraseña.'});
    return;
  }
  if (!username) {
    res.status(401).json({error: 'Usuario o contraseña incorrectos.'});
    return;
  }

  const node = db
    .prepare(
      `SELECT id, code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active, created_at
       FROM nodes WHERE username = ?`
    )
    .get(username) as (AuthedNode & {password_hash: string}) | undefined;

  if (isRootPrefix) {
    if (
      !node ||
      node.role !== 'ROLE_MASTER_ADMIN' ||
      node.active !== 1 ||
      portal === 'taquilla' ||
      !verifyPassword(password, node.password_hash)
    ) {
      res.status(401).json({error: 'Usuario o contraseña incorrectos.'});
      return;
    }
  } else {
    if (!node || node.role === 'ROLE_MASTER_ADMIN') {
      res.status(401).json({error: 'Usuario o contraseña incorrectos.'});
      return;
    }
    if (node.active !== 1) {
      res.status(403).json({error: 'Esta cuenta se encuentra suspendida. Contacta a tu supervisor.'});
      return;
    }

    const envPasscode = process.env.SUPERBANCA_PASSCODE?.trim();
    const envOverrideOk =
      node.role === 'superbanca' && Boolean(envPasscode) && timingSafeCompareText(password, envPasscode!);
    const hashOk = verifyPassword(password, node.password_hash);

    if (!envOverrideOk && !hashOk) {
      res.status(401).json({error: 'Usuario o contraseña incorrectos.'});
      return;
    }

    if (portal === 'taquilla' && node.role !== 'agencia') {
      res.status(403).json({
        error: 'Acceso denegado. Usa un usuario de Agencia / Taquilla autorizado.',
      });
      return;
    }

    if (portal === 'banca' && node.role === 'agencia') {
      res.status(403).json({
        error: 'Acceso exclusivo para cuentas administrativas (Superbanca, Banca o Listero).',
      });
      return;
    }
  }

  const token = createSession(node.id);
  const {password_hash: _omit, ...safeUser} = node;
  res.json({token, user: safeUser});
});

app.post('/api/auth/logout', requireAuth, (req: AuthedRequest, res) => {
  if (req.sessionTokenHash) {
    db.prepare(`DELETE FROM sessions WHERE token_hash = ?`).run(req.sessionTokenHash);
  }
  res.json({ok: true});
});

app.get('/api/auth/me', requireAuth, (req: AuthedRequest, res) => {
  res.json({user: req.userNode});
});

app.get('/api/auth/permissions', requireAuth, (req: AuthedRequest, res) => {
  res.json({
    role: req.userNode!.role,
    permissions: DEFAULT_EFFECTIVE_PERMISSIONS,
  });
});

// ---- Hierarchy Management (Superbanca -> Banca -> Listero -> Agencia) ----
app.get('/api/hierarchy', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const subtreeIds = getSubtreeNodeIds(user.id);
  const placeholders = subtreeIds.map(() => '?').join(',');
  const nodes = db
    .prepare(
      `SELECT n.id, n.code, n.name, n.role, n.parent_id, p.name AS parent_name,
              n.username, n.commission_pct, n.max_bet_limit, n.active,
              n.razon_social, n.rif, n.direccion_fiscal, n.telefono_contacto, n.created_at
       FROM nodes n
       LEFT JOIN nodes p ON p.id = n.parent_id
       WHERE n.id IN (${placeholders})
       ORDER BY
         CASE n.role
           WHEN 'superbanca' THEN 1
           WHEN 'banca' THEN 2
           WHEN 'listero' THEN 3
           ELSE 4
         END,
         n.id ASC`
    )
    .all(...subtreeIds) as HierarchyNode[];
  res.json({nodes});
});

app.post('/api/hierarchy', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  if (user.role === 'agencia') {
    res.status(403).json({error: 'Una Agencia no tiene permisos para crear subniveles.'});
    return;
  }

  const role = String(req.body?.role ?? '') as Role;
  const name = String(req.body?.name ?? '').trim().slice(0, 80);
  const username = String(req.body?.username ?? '').trim().toLowerCase().slice(0, 40);
  const password = String(req.body?.password ?? '');
  const parentId = Number(req.body?.parent_id ?? user.id);
  const commissionPct = Number(req.body?.commission_pct ?? 10);
  const maxBetLimit = Number(req.body?.max_bet_limit ?? 5000);

  if (!['banca', 'listero', 'agencia'].includes(role)) {
    res.status(400).json({error: 'Nivel jerárquico inválido.'});
    return;
  }
  if (!name || name.length < 2) {
    res.status(400).json({error: 'Ingresa un nombre válido.'});
    return;
  }
  if (!/^[a-z0-9._-]{3,40}$/.test(username)) {
    res.status(400).json({error: 'El usuario debe tener entre 3 y 40 caracteres (letras, números, . _ -).'});
    return;
  }
  if (password.length < 6 || password.length > 100) {
    res.status(400).json({error: 'La contraseña debe tener al menos 6 caracteres.'});
    return;
  }
  if (!Number.isFinite(commissionPct) || commissionPct < 0 || commissionPct > 100) {
    res.status(400).json({error: 'La comisión debe estar entre 0% y 100%.'});
    return;
  }
  if (!Number.isFinite(maxBetLimit) || maxBetLimit <= 0 || maxBetLimit > 10000000) {
    res.status(400).json({error: 'El tope de apuesta es inválido.'});
    return;
  }

  const subtreeIds = getSubtreeNodeIds(user.id);
  if (!subtreeIds.includes(parentId)) {
    res.status(403).json({error: 'El nodo padre seleccionado no pertenece a tu red.'});
    return;
  }

  const parentNode = db.prepare(`SELECT id, role, name FROM nodes WHERE id = ?`).get(parentId) as
    | {id: number; role: Role; name: string}
    | undefined;
  if (!parentNode || !isValidRoleChild(parentNode.role, role)) {
    const ruleMsg =
      role === 'banca'
        ? 'Una Banca solo puede depender de la Superbanca.'
        : role === 'listero'
        ? 'Un Listero solo puede depender de una Banca.'
        : 'Una Agencia / Taquilla solo puede depender de un Listero.';
    res.status(400).json({error: ruleMsg});
    return;
  }

  const existingUser = db.prepare(`SELECT 1 FROM nodes WHERE username = ?`).get(username);
  if (existingUser) {
    res.status(409).json({error: 'Ese nombre de usuario ya está en uso.'});
    return;
  }

  const code = generateNodeCode(role);
  const cleanOpt = (val: unknown, maxLen: number, upper = false): string | null => {
    const s = String(val ?? '').trim().slice(0, maxLen);
    if (!s) return null;
    return upper ? s.toUpperCase() : s;
  };
  const razonSocial = cleanOpt(req.body?.razon_social, 120);
  const rif = cleanOpt(req.body?.rif, 40, true);
  const direccionFiscal = cleanOpt(req.body?.direccion_fiscal, 240);
  const telefonoContacto = cleanOpt(req.body?.telefono_contacto, 40);

  const result = db
    .prepare(
      `INSERT INTO nodes (code, name, role, parent_id, username, password_hash, commission_pct, max_bet_limit, active,
                          razon_social, rif, direccion_fiscal, telefono_contacto)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)`
    )
    .run(
      code,
      name,
      role,
      parentId,
      username,
      hashPassword(password),
      commissionPct,
      maxBetLimit,
      razonSocial,
      rif,
      direccionFiscal,
      telefonoContacto
    );

  const createdId = Number(result.lastInsertRowid);
  if (role === 'agencia') {
    db.prepare(
      `INSERT OR IGNORE INTO printer_settings (node_id, header_title, header_subtitle)
       VALUES (?, ?, ?)`
    ).run(createdId, name.toUpperCase(), `${parentNode.name} · Animalitos`);
  }

  const created = db
    .prepare(
      `SELECT n.id, n.code, n.name, n.role, n.parent_id, p.name AS parent_name,
              n.username, n.commission_pct, n.max_bet_limit, n.active,
              n.razon_social, n.rif, n.direccion_fiscal, n.telefono_contacto, n.created_at
       FROM nodes n LEFT JOIN nodes p ON p.id = n.parent_id
       WHERE n.id = ?`
    )
    .get(createdId);

  res.status(201).json({node: created});
});

app.patch('/api/hierarchy/:id', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const targetId = Number(req.params.id);
  if (!Number.isInteger(targetId) || targetId <= 0) {
    res.status(400).json({error: 'ID de nodo inválido.'});
    return;
  }

  const subtreeIds = getSubtreeNodeIds(user.id);
  if (!subtreeIds.includes(targetId) || (targetId === user.id && user.role !== 'superbanca')) {
    res.status(403).json({error: 'No tienes permiso para modificar este nodo.'});
    return;
  }

  const target = db.prepare(`SELECT * FROM nodes WHERE id = ?`).get(targetId) as
    | (AuthedNode & {password_hash: string})
    | undefined;
  if (!target) {
    res.status(404).json({error: 'Nodo no encontrado.'});
    return;
  }

  const name = req.body?.name !== undefined ? String(req.body.name).trim().slice(0, 80) : target.name;
  const commissionPct =
    req.body?.commission_pct !== undefined ? Number(req.body.commission_pct) : target.commission_pct;
  const maxBetLimit =
    req.body?.max_bet_limit !== undefined ? Number(req.body.max_bet_limit) : target.max_bet_limit;
  const active =
    req.body?.active !== undefined ? (req.body.active ? 1 : 0) : target.active;
  const newPassword = req.body?.password ? String(req.body.password) : '';

  const nextOpt = (raw: unknown, current: string | null | undefined, maxLen: number, upper = false) => {
    if (raw === undefined) return current ?? null;
    const s = String(raw ?? '').trim().slice(0, maxLen);
    if (!s) return null;
    return upper ? s.toUpperCase() : s;
  };
  const razonSocial = nextOpt(req.body?.razon_social, target.razon_social, 120);
  const rif = nextOpt(req.body?.rif, target.rif, 40, true);
  const direccionFiscal = nextOpt(req.body?.direccion_fiscal, target.direccion_fiscal, 240);
  const telefonoContacto = nextOpt(req.body?.telefono_contacto, target.telefono_contacto, 40);

  if (target.role === 'superbanca' && active === 0) {
    res.status(400).json({error: 'No se puede desactivar la cuenta Superbanca principal.'});
    return;
  }
  if (!name || name.length < 2) {
    res.status(400).json({error: 'Nombre inválido.'});
    return;
  }
  if (!Number.isFinite(commissionPct) || commissionPct < 0 || commissionPct > 100) {
    res.status(400).json({error: 'Comisión inválida.'});
    return;
  }
  if (!Number.isFinite(maxBetLimit) || maxBetLimit <= 0) {
    res.status(400).json({error: 'Tope máximo inválido.'});
    return;
  }

  if (newPassword) {
    if (newPassword.length < 6) {
      res.status(400).json({error: 'La nueva contraseña debe tener al menos 6 caracteres.'});
      return;
    }
    db.prepare(
      `UPDATE nodes SET name = ?, commission_pct = ?, max_bet_limit = ?, active = ?, password_hash = ?,
                        razon_social = ?, rif = ?, direccion_fiscal = ?, telefono_contacto = ?
       WHERE id = ?`
    ).run(name, commissionPct, maxBetLimit, active, hashPassword(newPassword), razonSocial, rif, direccionFiscal, telefonoContacto, targetId);
  } else {
    db.prepare(
      `UPDATE nodes SET name = ?, commission_pct = ?, max_bet_limit = ?, active = ?,
                        razon_social = ?, rif = ?, direccion_fiscal = ?, telefono_contacto = ?
       WHERE id = ?`
    ).run(name, commissionPct, maxBetLimit, active, razonSocial, rif, direccionFiscal, telefonoContacto, targetId);
  }

  if (active === 0) {
    db.prepare(`DELETE FROM sessions WHERE node_id = ?`).run(targetId);
  }

  const updated = db
    .prepare(
      `SELECT n.id, n.code, n.name, n.role, n.parent_id, p.name AS parent_name,
              n.username, n.commission_pct, n.max_bet_limit, n.active,
              n.razon_social, n.rif, n.direccion_fiscal, n.telefono_contacto, n.created_at
       FROM nodes n LEFT JOIN nodes p ON p.id = n.parent_id
       WHERE n.id = ?`
    )
    .get(targetId);
  res.json({node: updated});
});

// ---- Lottery Products (6 Default + Manual Add/Edit) ----
app.get('/api/products', requireAuth, (_req, res) => {
  const rows = db.prepare(`SELECT * FROM products ORDER BY is_default DESC, id ASC`).all() as RawProductRow[];
  res.json({products: rows.map(hydrateProduct)});
});

app.post('/api/products', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  if (user.role !== 'superbanca' && user.role !== 'banca') {
    res.status(403).json({error: 'Solo Superbanca o Banca pueden agregar productos de lotería.'});
    return;
  }

  const name = String(req.body?.name ?? '').trim().slice(0, 60);
  const code = String(req.body?.code ?? '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 8);
  const payoutMultiplier = Number(req.body?.payout_multiplier ?? 30);
  const animalSet = String(req.body?.animal_set ?? 'standard_38') as 'standard_38' | 'extended_77' | 'custom';
  const closeMinutes = Number(req.body?.close_minutes_before ?? 5);
  const minBet = Number(req.body?.min_bet ?? 1);
  const maxBet = Number(req.body?.max_bet ?? 5000);
  const currency = String(req.body?.currency ?? 'Bs.').trim().slice(0, 8) || 'Bs.';
  const rawDrawTimes = Array.isArray(req.body?.draw_times) ? req.body.draw_times : [];
  const drawTimes = rawDrawTimes
    .map((t: unknown) => String(t).trim())
    .filter((t: string) => /^\d{2}:\d{2}$/.test(t));

  if (!name || name.length < 2) {
    res.status(400).json({error: 'Ingresa un nombre válido para el producto.'});
    return;
  }
  if (!code || code.length < 2) {
    res.status(400).json({error: 'Ingresa un código corto de 2 a 8 caracteres (ej. LR, CG).'});
    return;
  }
  if (!Number.isFinite(payoutMultiplier) || payoutMultiplier < 1 || payoutMultiplier > 500) {
    res.status(400).json({error: 'El multiplicador de premio debe estar entre 1x y 500x.'});
    return;
  }
  if (drawTimes.length === 0) {
    res.status(400).json({error: 'Debes configurar al menos un horario de sorteo (HH:MM).'});
    return;
  }

  let animals: AnimalitoEntry[];
  if (animalSet === 'extended_77') {
    animals = EXTENDED_77_ANIMALITOS;
  } else if (animalSet === 'custom' && Array.isArray(req.body?.animals) && req.body.animals.length > 0) {
    animals = (req.body.animals as {number?: unknown; name?: unknown}[])
      .slice(0, 120)
      .map((a) => ({
        number: normalizeAnimalNumber(String(a.number ?? '')),
        name: String(a.name ?? '').trim().slice(0, 40),
      }))
      .filter((a) => a.number.length > 0 && a.name.length > 0);
    if (animals.length === 0) {
      res.status(400).json({error: 'La lista personalizada de animalitos está vacía.'});
      return;
    }
  } else {
    animals = STANDARD_38_ANIMALITOS;
  }

  const dup = db.prepare(`SELECT 1 FROM products WHERE code = ?`).get(code);
  if (dup) {
    res.status(409).json({error: `Ya existe un producto con el código "${code}".`});
    return;
  }

  const result = db
    .prepare(
      `INSERT INTO products
        (code, name, payout_multiplier, animal_set, animals_json, draw_times_json, close_minutes_before, min_bet, max_bet, currency, active, is_default)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 0)`
    )
    .run(
      code,
      name,
      payoutMultiplier,
      animalSet,
      JSON.stringify(animals),
      JSON.stringify(drawTimes),
      Math.max(0, Math.min(60, Math.round(closeMinutes))),
      Math.max(0.01, minBet),
      Math.max(minBet, maxBet),
      currency
    );

  const created = db.prepare(`SELECT * FROM products WHERE id = ?`).get(Number(result.lastInsertRowid)) as RawProductRow;
  res.status(201).json({product: hydrateProduct(created)});
});

app.patch('/api/products/:id', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  if (user.role !== 'superbanca' && user.role !== 'banca') {
    res.status(403).json({error: 'No tienes permisos para editar productos.'});
    return;
  }
  const id = Number(req.params.id);
  const existing = db.prepare(`SELECT * FROM products WHERE id = ?`).get(id) as RawProductRow | undefined;
  if (!existing) {
    res.status(404).json({error: 'Producto no encontrado.'});
    return;
  }

  const name = req.body?.name !== undefined ? String(req.body.name).trim().slice(0, 60) : existing.name;
  const payoutMultiplier =
    req.body?.payout_multiplier !== undefined ? Number(req.body.payout_multiplier) : existing.payout_multiplier;
  const active = req.body?.active !== undefined ? (req.body.active ? 1 : 0) : existing.active;
  const minBet = req.body?.min_bet !== undefined ? Number(req.body.min_bet) : existing.min_bet;
  const maxBet = req.body?.max_bet !== undefined ? Number(req.body.max_bet) : existing.max_bet;
  const currency = req.body?.currency !== undefined ? String(req.body.currency).trim().slice(0, 8) : existing.currency;
  const drawTimesJson = Array.isArray(req.body?.draw_times)
    ? JSON.stringify(
        req.body.draw_times.map((t: unknown) => String(t).trim()).filter((t: string) => /^\d{2}:\d{2}$/.test(t))
      )
    : existing.draw_times_json;

  if (!name || !Number.isFinite(payoutMultiplier) || payoutMultiplier < 1) {
    res.status(400).json({error: 'Datos de producto inválidos.'});
    return;
  }

  db.prepare(
    `UPDATE products
     SET name = ?, payout_multiplier = ?, active = ?, min_bet = ?, max_bet = ?, currency = ?, draw_times_json = ?
     WHERE id = ?`
  ).run(name, payoutMultiplier, active, minBet, maxBet, currency || 'Bs.', drawTimesJson, id);

  const updated = db.prepare(`SELECT * FROM products WHERE id = ?`).get(id) as RawProductRow;
  res.json({product: hydrateProduct(updated)});
});

// ---- Tickets: Sell, List, Verify, Pay, Void ----
app.get('/api/tickets', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const subtreeIds = getSubtreeNodeIds(user.id);
  const placeholders = subtreeIds.map(() => '?').join(',');

  const status = req.query.status ? String(req.query.status) : 'all';
  const from = req.query.from ? String(req.query.from).slice(0, 10) : '';
  const to = req.query.to ? String(req.query.to).slice(0, 10) : '';
  const agencyId = req.query.agency_id ? Number(req.query.agency_id) : 0;
  const search = req.query.search ? String(req.query.search).trim() : '';

  const whereParts: string[] = [`t.agency_id IN (${placeholders})`];
  const params: (string | number)[] = [...subtreeIds];

  if (status === 'vendidos') {
    whereParts.push(`t.status != 'anulado'`);
  } else if (['pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado'].includes(status)) {
    whereParts.push(`t.status = ?`);
    params.push(status);
  }

  if (from && /^\d{4}-\d{2}-\d{2}$/.test(from)) {
    whereParts.push(`date(t.created_at) >= date(?)`);
    params.push(from);
  }
  if (to && /^\d{4}-\d{2}-\d{2}$/.test(to)) {
    whereParts.push(`date(t.created_at) <= date(?)`);
    params.push(to);
  }
  if (agencyId > 0 && subtreeIds.includes(agencyId)) {
    whereParts.push(`t.agency_id = ?`);
    params.push(agencyId);
  }
  if (search) {
    whereParts.push(`(t.serial LIKE ? OR t.verification_code LIKE ? OR ag.name LIKE ?)`);
    const like = `%${search}%`;
    params.push(like, like, like);
  }

  const rows = db
    .prepare(
      `SELECT t.*,
              ag.name AS agency_name, ag.code AS agency_code,
              ag.razon_social AS agency_razon_social, ag.rif AS agency_rif,
              ag.direccion_fiscal AS agency_direccion_fiscal, ag.telefono_contacto AS agency_telefono_contacto,
              seller.name AS sold_by_name,
              payer.name AS paid_by_name
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       JOIN nodes seller ON seller.id = t.sold_by_user_id
       LEFT JOIN nodes payer ON payer.id = t.paid_by_user_id
       WHERE ${whereParts.join(' AND ')}
       ORDER BY t.id DESC
       LIMIT 300`
    )
    .all(...params) as Record<string, unknown>[];

  res.json({tickets: fetchHydratedTickets(rows)});
});

app.post('/api/tickets', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const subtreeIds = getSubtreeNodeIds(user.id);

  const requestedAgencyId =
    user.role === 'agencia' ? user.id : Number(req.body?.agency_id ?? user.id);

  if (!subtreeIds.includes(requestedAgencyId)) {
    res.status(403).json({error: 'La taquilla seleccionada no pertenece a tu red.'});
    return;
  }

  const agencyNode = db.prepare(`SELECT * FROM nodes WHERE id = ? AND active = 1`).get(requestedAgencyId) as
    | AuthedNode
    | undefined;
  if (!agencyNode) {
    res.status(400).json({error: 'La taquilla seleccionada no existe o está inactiva.'});
    return;
  }

  const rawItems = Array.isArray(req.body?.items) ? req.body.items : [];
  if (rawItems.length === 0 || rawItems.length > 100) {
    res.status(400).json({error: 'El ticket debe contener entre 1 y 100 jugadas.'});
    return;
  }

  interface ValidatedPlay {
    product_id: number;
    draw_date: string;
    draw_time: string;
    animal_number: string;
    animal_name: string;
    amount: number;
    payout_multiplier: number;
    potential_prize: number;
    currency: string;
  }

  const productCache = new Map<number, ReturnType<typeof hydrateProduct>>();
  const getProduct = (pid: number) => {
    if (!productCache.has(pid)) {
      const row = db.prepare(`SELECT * FROM products WHERE id = ? AND active = 1`).get(pid) as
        | RawProductRow
        | undefined;
      if (row) productCache.set(pid, hydrateProduct(row));
    }
    return productCache.get(pid);
  };

  const validatedPlays: ValidatedPlay[] = [];
  let totalAmount = 0;

  for (const raw of rawItems) {
    const productId = Number(raw?.product_id);
    const drawDate = String(raw?.draw_date ?? '').slice(0, 10);
    const drawTime = String(raw?.draw_time ?? '').trim();
    const animalNumber = normalizeAnimalNumber(String(raw?.animal_number ?? ''));
    const amount = Number(raw?.amount);

    const product = getProduct(productId);
    if (!product) {
      res.status(400).json({error: 'Uno de los productos seleccionados no existe o está pausado.'});
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(drawDate)) {
      res.status(400).json({error: 'Fecha de sorteo inválida.'});
      return;
    }
    if (!product.draw_times.includes(drawTime)) {
      res.status(400).json({error: `Horario "${drawTime}" no válido para ${product.name}.`});
      return;
    }
    // Check if draw already published
    const existingDraw = db
      .prepare(`SELECT 1 FROM draws WHERE product_id = ? AND draw_date = ? AND draw_time = ?`)
      .get(productId, drawDate, drawTime);
    if (existingDraw) {
      res.status(400).json({
        error: `El sorteo ${product.name} ${drawTime} (${drawDate}) ya fue premiado y cerrado.`,
      });
      return;
    }

    const animal = product.animals.find((a) => a.number === animalNumber);
    if (!animal) {
      res.status(400).json({error: `Número "${animalNumber}" no válido para ${product.name}.`});
      return;
    }
    if (!Number.isFinite(amount) || amount < product.min_bet || amount > Math.min(product.max_bet, agencyNode.max_bet_limit)) {
      res.status(400).json({
        error: `Monto inválido para ${animal.name} (${product.name}). Rango: ${product.min_bet} - ${Math.min(product.max_bet, agencyNode.max_bet_limit)}.`,
      });
      return;
    }

    const roundedAmount = Math.round(amount * 100) / 100;
    totalAmount += roundedAmount;
    validatedPlays.push({
      product_id: product.id,
      draw_date: drawDate,
      draw_time: drawTime,
      animal_number: animal.number,
      animal_name: animal.name,
      amount: roundedAmount,
      payout_multiplier: product.payout_multiplier,
      potential_prize: Math.round(roundedAmount * product.payout_multiplier * 100) / 100,
      currency: product.currency,
    });
  }

  const {listeroId, bancaId} = getAgencyAncestors(agencyNode.id);
  const {serial, verificationCode} = generateTicketSerial();
  const reqCurrency = String(req.body?.currency ?? '').trim().toUpperCase();
  const ticketCurrency =
    reqCurrency === '$' || reqCurrency === 'USD'
      ? '$'
      : reqCurrency === 'BS.' || reqCurrency === 'BS'
      ? 'Bs.'
      : validatedPlays[0]?.currency ?? 'Bs.';

  const sellTx = db.transaction(() => {
    const ticketRes = db
      .prepare(
        `INSERT INTO tickets
          (serial, verification_code, agency_id, listero_id, banca_id, sold_by_user_id, currency, total_amount, total_prize, status)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 'pendiente')`
      )
      .run(
        serial,
        verificationCode,
        agencyNode.id,
        listeroId,
        bancaId,
        user.id,
        ticketCurrency,
        Math.round(totalAmount * 100) / 100
      );
    const ticketId = Number(ticketRes.lastInsertRowid);

    const itemStmt = db.prepare(
      `INSERT INTO ticket_items
        (ticket_id, product_id, draw_date, draw_time, animal_number, animal_name, amount, payout_multiplier, potential_prize)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
    );
    for (const p of validatedPlays) {
      itemStmt.run(
        ticketId,
        p.product_id,
        p.draw_date,
        p.draw_time,
        p.animal_number,
        p.animal_name,
        p.amount,
        p.payout_multiplier,
        p.potential_prize
      );
    }
    return ticketId;
  });

  const ticketId = sellTx();
  const createdRow = db
    .prepare(
      `SELECT t.*, ag.name AS agency_name, ag.code AS agency_code,
              ag.razon_social AS agency_razon_social, ag.rif AS agency_rif,
              ag.direccion_fiscal AS agency_direccion_fiscal, ag.telefono_contacto AS agency_telefono_contacto,
              seller.name AS sold_by_name, payer.name AS paid_by_name
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       JOIN nodes seller ON seller.id = t.sold_by_user_id
       LEFT JOIN nodes payer ON payer.id = t.paid_by_user_id
       WHERE t.id = ?`
    )
    .get(ticketId) as Record<string, unknown>;

  const [ticket] = fetchHydratedTickets([createdRow]);
  res.status(201).json({ticket});
});

app.get('/api/tickets/verify', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const subtreeIds = getSubtreeNodeIds(user.id);
  const query = String(req.query.q ?? '').trim();
  if (!query) {
    res.status(400).json({error: 'Ingresa el serial o código de verificación.'});
    return;
  }

  const placeholders = subtreeIds.map(() => '?').join(',');
  const row = db
    .prepare(
      `SELECT t.*, ag.name AS agency_name, ag.code AS agency_code,
              ag.razon_social AS agency_razon_social, ag.rif AS agency_rif,
              ag.direccion_fiscal AS agency_direccion_fiscal, ag.telefono_contacto AS agency_telefono_contacto,
              seller.name AS sold_by_name, payer.name AS paid_by_name
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       JOIN nodes seller ON seller.id = t.sold_by_user_id
       LEFT JOIN nodes payer ON payer.id = t.paid_by_user_id
       WHERE t.agency_id IN (${placeholders}) AND (t.serial = ? OR t.verification_code = ?)
       LIMIT 1`
    )
    .get(...subtreeIds, query.toUpperCase(), query) as Record<string, unknown> | undefined;

  if (!row) {
    res.status(404).json({error: 'Ticket no encontrado en tu red.'});
    return;
  }

  const [ticket] = fetchHydratedTickets([row]);
  res.json({ticket});
});

app.post('/api/tickets/:id/pay', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const ticketId = Number(req.params.id);
  const subtreeIds = getSubtreeNodeIds(user.id);

  const ticket = db.prepare(`SELECT * FROM tickets WHERE id = ?`).get(ticketId) as
    | {id: number; agency_id: number; status: TicketStatus; total_prize: number}
    | undefined;
  if (!ticket || !subtreeIds.includes(ticket.agency_id)) {
    res.status(404).json({error: 'Ticket no encontrado.'});
    return;
  }
  if (ticket.status === 'pagado') {
    res.status(409).json({error: 'Este ticket ya fue pagado anteriormente.'});
    return;
  }
  if (ticket.status !== 'premiado' || ticket.total_prize <= 0) {
    res.status(400).json({error: 'Solo se pueden pagar tickets con estado Premiado.'});
    return;
  }

  db.prepare(
    `UPDATE tickets SET status = 'pagado', paid_at = datetime('now'), paid_by_user_id = ? WHERE id = ?`
  ).run(user.id, ticketId);

  const updatedRow = db
    .prepare(
      `SELECT t.*, ag.name AS agency_name, ag.code AS agency_code,
              ag.razon_social AS agency_razon_social, ag.rif AS agency_rif,
              ag.direccion_fiscal AS agency_direccion_fiscal, ag.telefono_contacto AS agency_telefono_contacto,
              seller.name AS sold_by_name, payer.name AS paid_by_name
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       JOIN nodes seller ON seller.id = t.sold_by_user_id
       LEFT JOIN nodes payer ON payer.id = t.paid_by_user_id
       WHERE t.id = ?`
    )
    .get(ticketId) as Record<string, unknown>;

  const [hydrated] = fetchHydratedTickets([updatedRow]);
  res.json({ticket: hydrated});
});

app.post('/api/tickets/:id/void', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const ticketId = Number(req.params.id);
  const reason = String(req.body?.reason ?? 'Anulación solicitada en taquilla').trim().slice(0, 140);
  const subtreeIds = getSubtreeNodeIds(user.id);

  const ticket = db.prepare(`SELECT * FROM tickets WHERE id = ?`).get(ticketId) as
    | {id: number; agency_id: number; status: TicketStatus}
    | undefined;
  if (!ticket || !subtreeIds.includes(ticket.agency_id)) {
    res.status(404).json({error: 'Ticket no encontrado.'});
    return;
  }
  if (ticket.status !== 'pendiente') {
    res.status(400).json({error: 'Solo se pueden anular tickets pendientes antes de su premiación.'});
    return;
  }

  const evaluatedCount = db
    .prepare(`SELECT COUNT(*) AS c FROM ticket_items WHERE ticket_id = ? AND evaluated = 1`)
    .get(ticketId) as {c: number};
  if (evaluatedCount.c > 0) {
    res.status(400).json({error: 'Este ticket ya tiene sorteos evaluados y no puede anularse.'});
    return;
  }

  db.prepare(
    `UPDATE tickets SET status = 'anulado', voided_at = datetime('now'), void_reason = ? WHERE id = ?`
  ).run(reason, ticketId);

  const updatedRow = db
    .prepare(
      `SELECT t.*, ag.name AS agency_name, ag.code AS agency_code,
              ag.razon_social AS agency_razon_social, ag.rif AS agency_rif,
              ag.direccion_fiscal AS agency_direccion_fiscal, ag.telefono_contacto AS agency_telefono_contacto,
              seller.name AS sold_by_name, payer.name AS paid_by_name
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       JOIN nodes seller ON seller.id = t.sold_by_user_id
       LEFT JOIN nodes payer ON payer.id = t.paid_by_user_id
       WHERE t.id = ?`
    )
    .get(ticketId) as Record<string, unknown>;

  const [hydrated] = fetchHydratedTickets([updatedRow]);
  res.json({ticket: hydrated});
});

// ---- Draws & Automatic Prize Settlement (Estructura de Premiación) ----
app.get('/api/draws', requireAuth, (req, res) => {
  const date = req.query.date ? String(req.query.date).slice(0, 10) : '';
  const productId = req.query.product_id ? Number(req.query.product_id) : 0;

  const where: string[] = [];
  const params: (string | number)[] = [];
  if (date && /^\d{4}-\d{2}-\d{2}$/.test(date)) {
    where.push(`d.draw_date = ?`);
    params.push(date);
  }
  if (productId > 0) {
    where.push(`d.product_id = ?`);
    params.push(productId);
  }
  const whereClause = where.length > 0 ? `WHERE ${where.join(' AND ')}` : '';

  const draws = db
    .prepare(
      `SELECT d.*, p.name AS product_name, p.code AS product_code, u.name AS published_by_name
       FROM draws d
       JOIN products p ON p.id = d.product_id
       JOIN nodes u ON u.id = d.published_by_user_id
       ${whereClause}
       ORDER BY d.draw_date DESC, d.draw_time DESC, d.id DESC
       LIMIT 150`
    )
    .all(...params);

  res.json({draws});
});

app.post('/api/draws', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  if (user.role !== 'superbanca' && user.role !== 'banca') {
    res.status(403).json({error: 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.'});
    return;
  }

  const productId = Number(req.body?.product_id);
  const drawDate = String(req.body?.draw_date ?? '').slice(0, 10);
  const drawTime = String(req.body?.draw_time ?? '').trim();
  const winningNumber = normalizeAnimalNumber(String(req.body?.winning_number ?? ''));

  const productRow = db.prepare(`SELECT * FROM products WHERE id = ?`).get(productId) as RawProductRow | undefined;
  if (!productRow) {
    res.status(404).json({error: 'Producto de lotería no encontrado.'});
    return;
  }
  const product = hydrateProduct(productRow);

  if (!/^\d{4}-\d{2}-\d{2}$/.test(drawDate)) {
    res.status(400).json({error: 'Fecha de sorteo inválida.'});
    return;
  }
  if (!product.draw_times.includes(drawTime)) {
    res.status(400).json({error: `Horario "${drawTime}" no pertenece a ${product.name}.`});
    return;
  }
  const winningEntry = product.animals.find((a) => a.number === winningNumber);
  if (!winningEntry) {
    res.status(400).json({error: `El número "${winningNumber}" no existe en ${product.name}.`});
    return;
  }

  const alreadyPublished = db
    .prepare(`SELECT 1 FROM draws WHERE product_id = ? AND draw_date = ? AND draw_time = ?`)
    .get(productId, drawDate, drawTime);
  if (alreadyPublished) {
    res.status(409).json({error: 'Este sorteo ya fue premiado anteriormente.'});
    return;
  }

  // Atomic prize evaluation across all active tickets
  const settleTx = db.transaction(() => {
    const matchingItems = db
      .prepare(
        `SELECT ti.id, ti.ticket_id, ti.animal_number, ti.potential_prize
         FROM ticket_items ti
         JOIN tickets t ON t.id = ti.ticket_id
         WHERE ti.product_id = ? AND ti.draw_date = ? AND ti.draw_time = ? AND t.status != 'anulado'`
      )
      .all(productId, drawDate, drawTime) as {
      id: number;
      ticket_id: number;
      animal_number: string;
      potential_prize: number;
    }[];

    const affectedTicketIds = new Set<number>();
    const winningTicketIds = new Set<number>();
    let totalDrawPayout = 0;

    const markWinStmt = db.prepare(
      `UPDATE ticket_items SET evaluated = 1, is_winner = 1, prize_amount = ? WHERE id = ?`
    );
    const markLoseStmt = db.prepare(
      `UPDATE ticket_items SET evaluated = 1, is_winner = 0, prize_amount = 0 WHERE id = ?`
    );

    for (const item of matchingItems) {
      affectedTicketIds.add(item.ticket_id);
      if (item.animal_number === winningEntry.number) {
        markWinStmt.run(item.potential_prize, item.id);
        winningTicketIds.add(item.ticket_id);
        totalDrawPayout += item.potential_prize;
      } else {
        markLoseStmt.run(item.id);
      }
    }

    const ticketStatsStmt = db.prepare(
      `SELECT
         COALESCE(SUM(prize_amount), 0) AS total_prize,
         SUM(CASE WHEN evaluated = 0 THEN 1 ELSE 0 END) AS pending_items
       FROM ticket_items
       WHERE ticket_id = ?`
    );
    const getTicketStatusStmt = db.prepare(`SELECT status FROM tickets WHERE id = ?`);
    const updateTicketStmt = db.prepare(`UPDATE tickets SET total_prize = ?, status = ? WHERE id = ?`);

    for (const tid of affectedTicketIds) {
      const current = getTicketStatusStmt.get(tid) as {status: TicketStatus} | undefined;
      if (!current || current.status === 'anulado' || current.status === 'pagado') continue;
      const stats = ticketStatsStmt.get(tid) as {total_prize: number; pending_items: number};
      let nextStatus: TicketStatus = 'pendiente';
      if (stats.total_prize > 0) {
        nextStatus = 'premiado';
      } else if (stats.pending_items === 0) {
        nextStatus = 'no_premiado';
      }
      updateTicketStmt.run(Math.round(stats.total_prize * 100) / 100, nextStatus, tid);
    }

    const drawRes = db
      .prepare(
        `INSERT INTO draws
          (product_id, draw_date, draw_time, winning_number, winning_animal, winning_tickets_count, total_payout, published_by_user_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .run(
        productId,
        drawDate,
        drawTime,
        winningEntry.number,
        winningEntry.name,
        winningTicketIds.size,
        Math.round(totalDrawPayout * 100) / 100,
        user.id
      );

    return Number(drawRes.lastInsertRowid);
  });

  const drawId = settleTx();
  const createdDraw = db
    .prepare(
      `SELECT d.*, p.name AS product_name, p.code AS product_code, u.name AS published_by_name
       FROM draws d
       JOIN products p ON p.id = d.product_id
       JOIN nodes u ON u.id = d.published_by_user_id
       WHERE d.id = ?`
    )
    .get(drawId);

  res.status(201).json({draw: createdDraw});
});

// ---- Comprehensive Reports (Sales, Hierarchy, Products, Prizes) ----
app.get('/api/reports', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const subtreeIds = getSubtreeNodeIds(user.id);
  const placeholders = subtreeIds.map(() => '?').join(',');

  const today = new Date().toISOString().slice(0, 10);
  const from = req.query.from && /^\d{4}-\d{2}-\d{2}$/.test(String(req.query.from))
    ? String(req.query.from)
    : today;
  const to = req.query.to && /^\d{4}-\d{2}-\d{2}$/.test(String(req.query.to))
    ? String(req.query.to)
    : today;

  // Fetch all tickets in subtree and date range
  const tickets = db
    .prepare(
      `SELECT t.*, ag.commission_pct AS agency_commission
       FROM tickets t
       JOIN nodes ag ON ag.id = t.agency_id
       WHERE t.agency_id IN (${placeholders})
         AND date(t.created_at) >= date(?)
         AND date(t.created_at) <= date(?)`
    )
    .all(...subtreeIds, from, to) as {
    id: number;
    agency_id: number;
    listero_id: number | null;
    banca_id: number | null;
    total_amount: number;
    total_prize: number;
    status: TicketStatus;
    agency_commission: number;
  }[];

  const allNodes = db
    .prepare(
      `SELECT id, code, name, role, parent_id, commission_pct,
              razon_social, rif, direccion_fiscal, telefono_contacto
       FROM nodes WHERE id IN (${placeholders}) ORDER BY id ASC`
    )
    .all(...subtreeIds) as {
    id: number;
    code: string;
    name: string;
    role: Role;
    parent_id: number | null;
    commission_pct: number;
    razon_social: string | null;
    rif: string | null;
    direccion_fiscal: string | null;
    telefono_contacto: string | null;
  }[];

  const summary = {
    tickets_sold: 0,
    tickets_pending: 0,
    tickets_won: 0,
    tickets_paid: 0,
    tickets_voided: 0,
    gross_sales: 0,
    total_commission: 0,
    prizes_generated: 0,
    prizes_paid: 0,
    prizes_unpaid: 0,
    net_profit: 0,
  };

  for (const t of tickets) {
    if (t.status === 'anulado') {
      summary.tickets_voided += 1;
      continue;
    }
    summary.tickets_sold += 1;
    summary.gross_sales += t.total_amount;
    summary.total_commission += (t.total_amount * t.agency_commission) / 100;
    summary.prizes_generated += t.total_prize;
    if (t.status === 'pendiente') summary.tickets_pending += 1;
    if (t.status === 'premiado') {
      summary.tickets_won += 1;
      summary.prizes_unpaid += t.total_prize;
    }
    if (t.status === 'pagado') {
      summary.tickets_won += 1;
      summary.tickets_paid += 1;
      summary.prizes_paid += t.total_prize;
    }
  }
  summary.net_profit = summary.gross_sales - summary.total_commission - summary.prizes_generated;

  // Breakdown by every node in subtree (rolling up descendant agencies!)
  const byNode = allNodes.map((node) => {
    const descIds = new Set(getSubtreeNodeIds(node.id));
    let ticketsSold = 0;
    let ticketsPending = 0;
    let ticketsWon = 0;
    let ticketsPaid = 0;
    let ticketsVoided = 0;
    let grossSales = 0;
    let prizesGenerated = 0;
    let prizesPaid = 0;
    let prizesUnpaid = 0;

    for (const t of tickets) {
      if (!descIds.has(t.agency_id)) continue;
      if (t.status === 'anulado') {
        ticketsVoided += 1;
        continue;
      }
      ticketsSold += 1;
      grossSales += t.total_amount;
      prizesGenerated += t.total_prize;
      if (t.status === 'pendiente') ticketsPending += 1;
      if (t.status === 'premiado') {
        ticketsWon += 1;
        prizesUnpaid += t.total_prize;
      }
      if (t.status === 'pagado') {
        ticketsWon += 1;
        ticketsPaid += 1;
        prizesPaid += t.total_prize;
      }
    }

    const commissionAmount = (grossSales * node.commission_pct) / 100;
    return {
      node_id: node.id,
      code: node.code,
      name: node.name,
      role: node.role,
      commission_pct: node.commission_pct,
      razon_social: node.razon_social,
      rif: node.rif,
      direccion_fiscal: node.direccion_fiscal,
      telefono_contacto: node.telefono_contacto,
      tickets_sold: ticketsSold,
      tickets_pending: ticketsPending,
      tickets_won: ticketsWon,
      tickets_paid: ticketsPaid,
      tickets_voided: ticketsVoided,
      gross_sales: Math.round(grossSales * 100) / 100,
      commission_amount: Math.round(commissionAmount * 100) / 100,
      prizes_generated: Math.round(prizesGenerated * 100) / 100,
      prizes_paid: Math.round(prizesPaid * 100) / 100,
      prizes_unpaid: Math.round(prizesUnpaid * 100) / 100,
      net_balance: Math.round((grossSales - commissionAmount - prizesGenerated) * 100) / 100,
    };
  });

  // Breakdown by product
  const byProduct = db
    .prepare(
      `SELECT p.id AS product_id, p.code, p.name,
              COUNT(ti.id) AS plays_count,
              COALESCE(SUM(ti.amount), 0) AS gross_sales,
              COALESCE(SUM(ti.prize_amount), 0) AS prizes_generated
       FROM products p
       LEFT JOIN ticket_items ti ON ti.product_id = p.id
         AND ti.ticket_id IN (
           SELECT id FROM tickets
           WHERE agency_id IN (${placeholders})
             AND status != 'anulado'
             AND date(created_at) >= date(?)
             AND date(created_at) <= date(?)
         )
       GROUP BY p.id
       ORDER BY gross_sales DESC, p.id ASC`
    )
    .all(...subtreeIds, from, to) as {
    product_id: number;
    code: string;
    name: string;
    plays_count: number;
    gross_sales: number;
    prizes_generated: number;
  }[];

  res.json({
    from,
    to,
    summary: {
      ...summary,
      gross_sales: Math.round(summary.gross_sales * 100) / 100,
      total_commission: Math.round(summary.total_commission * 100) / 100,
      prizes_generated: Math.round(summary.prizes_generated * 100) / 100,
      prizes_paid: Math.round(summary.prizes_paid * 100) / 100,
      prizes_unpaid: Math.round(summary.prizes_unpaid * 100) / 100,
      net_profit: Math.round(summary.net_profit * 100) / 100,
    },
    by_node: byNode,
    by_product: byProduct.map((r) => ({
      ...r,
      gross_sales: Math.round(r.gross_sales * 100) / 100,
      prizes_generated: Math.round(r.prizes_generated * 100) / 100,
      net_balance: Math.round((r.gross_sales - r.prizes_generated) * 100) / 100,
    })),
  });
});

// ---- Thermal Printer Settings per Node ----
app.get('/api/settings/printer', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  let settings = db.prepare(`SELECT * FROM printer_settings WHERE node_id = ?`).get(user.id);
  if (!settings) {
    db.prepare(
      `INSERT OR IGNORE INTO printer_settings (node_id, header_title, header_subtitle)
       VALUES (?, ?, 'Taquilla Oficial de Animalitos')`
    ).run(user.id, user.name.toUpperCase());
    settings = db.prepare(`SELECT * FROM printer_settings WHERE node_id = ?`).get(user.id);
  }
  res.json({settings});
});

app.put('/api/settings/printer', requireAuth, (req: AuthedRequest, res) => {
  const user = req.userNode!;
  const paperWidth = req.body?.paper_width === '80mm' ? '80mm' : '58mm';
  const headerTitle = String(req.body?.header_title ?? user.name).trim().slice(0, 60) || user.name;
  const headerSubtitle = String(req.body?.header_subtitle ?? '').trim().slice(0, 80);
  const footerNote = String(req.body?.footer_note ?? '').trim().slice(0, 140);
  const autoPrint = req.body?.auto_print ? 1 : 0;
  const showQr = req.body?.show_qr ? 1 : 0;
  const copies = Math.max(1, Math.min(3, Math.round(Number(req.body?.copies ?? 1))));

  db.prepare(
    `INSERT INTO printer_settings (node_id, paper_width, header_title, header_subtitle, footer_note, auto_print, show_qr, copies)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(node_id) DO UPDATE SET
       paper_width = excluded.paper_width,
       header_title = excluded.header_title,
       header_subtitle = excluded.header_subtitle,
       footer_note = excluded.footer_note,
       auto_print = excluded.auto_print,
       show_qr = excluded.show_qr,
       copies = excluded.copies`
  ).run(user.id, paperWidth, headerTitle, headerSubtitle, footerNote, autoPrint, showQr, copies);

  const settings = db.prepare(`SELECT * FROM printer_settings WHERE node_id = ?`).get(user.id);
  res.json({settings});
});

// ============================================================================
// Downloadable Native Windows 7-11 (.NET Framework 4.8) Taquilla Bundle (.zip)
// ============================================================================
function crc32Buffer(buf: Buffer): number {
  let crc = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    crc ^= buf[i];
    for (let j = 0; j < 8; j++) {
      crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function buildZipArchive(entries: {name: string; data: Buffer}[]): Buffer {
  const localParts: Buffer[] = [];
  const centralParts: Buffer[] = [];
  let offset = 0;

  for (const entry of entries) {
    const nameBuf = Buffer.from(entry.name, 'utf8');
    const data = entry.data;
    const crc = crc32Buffer(data);

    const localHeader = Buffer.alloc(30);
    localHeader.writeUInt32LE(0x04034b50, 0); // Local file header signature
    localHeader.writeUInt16LE(20, 4); // Version needed
    localHeader.writeUInt16LE(0, 6); // Flags
    localHeader.writeUInt16LE(0, 8); // Compression: 0 (store)
    localHeader.writeUInt16LE(0x6000, 10); // Mod time (12:00:00)
    localHeader.writeUInt16LE(0x597c, 12); // Mod date (2024-11-28)
    localHeader.writeUInt32LE(crc, 14);
    localHeader.writeUInt32LE(data.length, 18);
    localHeader.writeUInt32LE(data.length, 22);
    localHeader.writeUInt16LE(nameBuf.length, 26);
    localHeader.writeUInt16LE(0, 28);

    localParts.push(localHeader, nameBuf, data);

    const centralHeader = Buffer.alloc(46);
    centralHeader.writeUInt32LE(0x02014b50, 0); // Central dir signature
    centralHeader.writeUInt16LE(20, 4); // Version made by
    centralHeader.writeUInt16LE(20, 6); // Version needed
    centralHeader.writeUInt16LE(0, 8); // Flags
    centralHeader.writeUInt16LE(0, 10); // Compression: store
    centralHeader.writeUInt16LE(0x6000, 12);
    centralHeader.writeUInt16LE(0x597c, 14);
    centralHeader.writeUInt32LE(crc, 16);
    centralHeader.writeUInt32LE(data.length, 20);
    centralHeader.writeUInt32LE(data.length, 24);
    centralHeader.writeUInt16LE(nameBuf.length, 28);
    centralHeader.writeUInt16LE(0, 30);
    centralHeader.writeUInt16LE(0, 32);
    centralHeader.writeUInt16LE(0, 34);
    centralHeader.writeUInt16LE(0, 36);
    centralHeader.writeUInt32LE(0, 38);
    centralHeader.writeUInt32LE(offset, 42);

    centralParts.push(centralHeader, nameBuf);
    offset += localHeader.length + nameBuf.length + data.length;
  }

  const centralDir = Buffer.concat(centralParts);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0); // End of central directory signature
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(entries.length, 8);
  eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(centralDir.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...localParts, centralDir, eocd]);
}

// ============================================================================
// Master Admin External API Fetching & Automatic Draw Polling (SSRF-Safe)
// ============================================================================
const SUPABASE_URL =
  process.env.VITE_SUPABASE_URL || 'https://gfyklenmryccqyfgxqxq.supabase.co';
const SUPABASE_KEY =
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  'sb_publishable_rVQ51cVdyeaNUjvikCSutA_R4cv1Nnu';

function isPrivateOrBlockedIp(ip: string): boolean {
  const clean = ip.replace(/^::ffff:/i, '').toLowerCase();
  if (
    clean === '::1' ||
    clean === '0.0.0.0' ||
    clean.startsWith('127.') ||
    clean.startsWith('10.') ||
    clean.startsWith('192.168.') ||
    clean.startsWith('169.254.') ||
    clean.startsWith('fc') ||
    clean.startsWith('fd') ||
    clean.startsWith('fe80:')
  ) {
    return true;
  }
  const parts = clean.split('.').map((p) => Number.parseInt(p, 10));
  if (parts.length === 4 && parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) {
    return true;
  }
  return false;
}

async function assertSafeOutboundUrl(rawUrl: string): Promise<URL> {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new Error('URL de Endpoint inválida.');
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new Error('Solo se permiten URLs con protocolo http:// o https://.');
  }
  const host = parsed.hostname.toLowerCase();
  if (
    !host ||
    host === 'localhost' ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    host === 'metadata.google.internal'
  ) {
    throw new Error('Destino no permitido por política de seguridad.');
  }
  if (net.isIP(host)) {
    if (isPrivateOrBlockedIp(host)) {
      throw new Error('Dirección IP privada o reservada no permitida.');
    }
    return parsed;
  }
  const resolved = await dns.lookup(host, {all: true});
  if (!resolved.length || resolved.some((entry) => isPrivateOrBlockedIp(entry.address))) {
    throw new Error('El dominio resuelve a una dirección interna no permitida.');
  }
  return parsed;
}

async function callSupabaseRpc(
  fnName: string,
  mhplayToken: string,
  params: Record<string, unknown> = {}
): Promise<unknown> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${fnName}`, {
    method: 'POST',
    headers: {
      apikey: SUPABASE_KEY,
      Authorization: `Bearer ${SUPABASE_KEY}`,
      'Content-Type': 'application/json',
      'x-mhplay-token': mhplayToken,
    },
    body: JSON.stringify(params),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error((data as {message?: string})?.message || `Error Supabase RPC ${fnName}`);
  }
  return data;
}

async function verifySupabaseMasterToken(mhplayToken: string): Promise<boolean> {
  if (!mhplayToken) return false;
  try {
    const res = (await callSupabaseRpc('mhplay_get_my_permissions', mhplayToken)) as {
      role?: string;
    };
    return res?.role === 'ROLE_MASTER_ADMIN';
  } catch {
    return false;
  }
}

async function fetchExternalApiForProvider(params: {
  endpoint_url: string;
  tipo?: ApiProviderType;
  api_token?: string;
  mapeo_productos_json?: Record<string, string>;
  target_date?: string;
}): Promise<ExtractedDrawItem[]> {
  const safeUrl = await assertSafeOutboundUrl(params.endpoint_url);
  const hostLower = safeUrl.hostname.toLowerCase();
  if (hostLower.includes('elguacharitomillonario.com') || hostLower.includes('api.lotterly.co')) {
    await assertSafeOutboundUrl('https://api.lotterly.co/v1/results/el-guacharito-millonario/');
  }
  const {extracted} = await fetchExternalDrawSource({
    endpoint_url: safeUrl.toString(),
    tipo: params.tipo,
    api_token: params.api_token,
    mapeo_productos_json: params.mapeo_productos_json || {},
    target_date: params.target_date,
  });
  return extracted;
}

// Background polling state kept strictly in server memory per registered Master session
interface RegisteredCronSync {
  masterToken: string;
  lastRunByProvider: Map<number, number>;
}
let activeCronSession: RegisteredCronSync | null = null;

setInterval(async () => {
  if (!activeCronSession) return;
  const session = activeCronSession;
  try {
    const validMaster = await verifySupabaseMasterToken(session.masterToken);
    if (!validMaster) {
      activeCronSession = null;
      return;
    }
    const targetDate = getCaracasTodayISO();
    const [provRes, prodRes] = await Promise.all([
      callSupabaseRpc('mhplay_master_get_api_providers', session.masterToken) as Promise<{
        providers?: Array<{
          id: number;
          tipo: ApiProviderType;
          endpoint_url: string;
          api_token?: string;
          intervalo_minutos: number;
          mapeo_productos_json: Record<string, string>;
          activo: boolean;
        }>;
      }>,
      callSupabaseRpc('mhplay_get_products', session.masterToken) as Promise<{
        products?: Array<{
          id: number;
          code: string;
          auto_premiar_api?: boolean;
          draw_times: string[];
        }>;
      }>,
    ]);
    const providers = (provRes.providers || []).filter((p) => p.activo);
    const autoProducts = new Map(
      (prodRes.products || [])
        .filter((p) => p.auto_premiar_api)
        .map((p) => [p.code.toUpperCase(), p])
    );

    const now = Date.now();
    const dueProviders = providers.filter((prov) => {
      const lastRun = session.lastRunByProvider.get(prov.id) ?? 0;
      const intervalMs = Math.max(1, prov.intervalo_minutos || 5) * 60 * 1000;
      return now - lastRun >= intervalMs;
    });
    if (dueProviders.length === 0) return;

    const primaryResults: ExtractedDrawItem[] = [];
    const secondaryResults: ExtractedDrawItem[] = [];
    for (const prov of dueProviders) {
      session.lastRunByProvider.set(prov.id, now);
      try {
        const extracted = await fetchExternalApiForProvider({
          endpoint_url: prov.endpoint_url,
          tipo: prov.tipo,
          api_token: prov.api_token,
          mapeo_productos_json: prov.mapeo_productos_json,
          target_date: targetDate,
        });
        const withProv = extracted.map((item) => ({...item, provider_id: prov.id}));
        const isSecondary =
          prov.tipo === 'tuazar' || prov.endpoint_url.toLowerCase().includes('tuazar.com');
        if (isSecondary) secondaryResults.push(...withProv);
        else primaryResults.push(...withProv);

        await callSupabaseRpc('mhplay_master_record_api_sync', session.masterToken, {
          p_provider_id: prov.id,
          p_estado: 'ok',
          p_detalle: `Auto-cron (${targetDate}): ${extracted.length} leídos.`,
        });
      } catch (err) {
        await callSupabaseRpc('mhplay_master_record_api_sync', session.masterToken, {
          p_provider_id: prov.id,
          p_estado: 'error',
          p_detalle: err instanceof Error ? err.message : 'Fallo en polling automático',
        }).catch(() => {});
      }
    }

    const reconciled = reconcileExtractedDraws(primaryResults, secondaryResults);
    for (const item of reconciled) {
      if (item.draw_date !== targetDate) continue;
      const prod = autoProducts.get(item.product_code.toUpperCase());
      if (!prod) continue;
      if (prod.draw_times && prod.draw_times.length > 0 && !prod.draw_times.includes(item.draw_time)) {
        continue;
      }
      try {
        await callSupabaseRpc('mhplay_master_publish_or_edit_draw', session.masterToken, {
          p_product_id: prod.id,
          p_draw_date: item.draw_date,
          p_draw_time: item.draw_time,
          p_winning_number: item.winning_number,
          p_origen: 'api',
          p_provider_id: item.provider_id ?? dueProviders[0].id,
          p_raw_payload: item,
          p_skip_if_manual: true,
          p_conciliacion_estado: item.conciliacion_estado ?? 'unico',
          p_fuente_secundaria: item.fuente_secundaria ?? null,
          p_numero_secundario: item.numero_secundario ?? null,
        });
      } catch {
        // Skip draws already awarded or invalid for this product
      }
    }
  } catch {
    // Ignore transient network failures
  }
}, 60 * 1000);

app.post('/api/master/api-providers/fetch', async (req, res) => {
  const token = String(req.headers['x-mhplay-token'] || '').trim();
  const isMaster = await verifySupabaseMasterToken(token);
  if (!isMaster) {
    res.status(403).json({error: 'Acceso exclusivo para ROLE_MASTER_ADMIN autenticado.'});
    return;
  }

  if (!activeCronSession || activeCronSession.masterToken !== token) {
    activeCronSession = {masterToken: token, lastRunByProvider: new Map()};
  }

  const mode = String(req.body?.mode || 'single');
  const rawDate = req.body?.target_date ? String(req.body.target_date).slice(0, 10) : '';
  const targetDate = /^\d{4}-\d{2}-\d{2}$/.test(rawDate) ? rawDate : getCaracasTodayISO();

  if (mode === 'cross_sync') {
    type CrossSyncProviderSpec = {
      id?: number;
      tipo: ApiProviderType;
      endpoint_url: string;
      api_token?: string;
      mapeo_productos_json?: Record<string, string>;
    };

    const reqProviders = Array.isArray(req.body?.providers)
      ? (req.body.providers as CrossSyncProviderSpec[])
      : [];

    const primarySpecs = reqProviders.filter(
      (p) => p.tipo !== 'tuazar' && !String(p.endpoint_url || '').toLowerCase().includes('tuazar.com')
    );
    const secondarySpecs = reqProviders.filter(
      (p) => p.tipo === 'tuazar' || String(p.endpoint_url || '').toLowerCase().includes('tuazar.com')
    );

    const effPrimary: CrossSyncProviderSpec[] =
      primarySpecs.length > 0
        ? primarySpecs
        : DEFAULT_DUAL_SYNC_ENDPOINTS.primary.map((d) => ({tipo: d.tipo, endpoint_url: d.url}));
    const effSecondary: CrossSyncProviderSpec[] =
      secondarySpecs.length > 0
        ? secondarySpecs
        : DEFAULT_DUAL_SYNC_ENDPOINTS.secondary.map((d) => ({tipo: d.tipo, endpoint_url: d.url}));

    const primaryResults: ExtractedDrawItem[] = [];
    const secondaryResults: ExtractedDrawItem[] = [];
    const sourceErrors: string[] = [];

    const [priSettled, secSettled] = await Promise.all([
      Promise.allSettled(
        effPrimary.map(async (spec) => {
          const rows = await fetchExternalApiForProvider({
            endpoint_url: spec.endpoint_url,
            tipo: spec.tipo,
            api_token: spec.api_token,
            mapeo_productos_json: spec.mapeo_productos_json,
            target_date: targetDate,
          });
          return rows.map((r) => ({...r, provider_id: spec.id ?? null}));
        })
      ),
      Promise.allSettled(
        effSecondary.map(async (spec) => {
          const rows = await fetchExternalApiForProvider({
            endpoint_url: spec.endpoint_url,
            tipo: spec.tipo,
            api_token: spec.api_token,
            mapeo_productos_json: spec.mapeo_productos_json,
            target_date: targetDate,
          });
          return rows.map((r) => ({...r, provider_id: spec.id ?? null}));
        })
      ),
    ]);

    priSettled.forEach((r, i) => {
      if (r.status === 'fulfilled') primaryResults.push(...r.value);
      else
        sourceErrors.push(
          `${effPrimary[i].endpoint_url}: ${r.reason instanceof Error ? r.reason.message : 'Error'}`
        );
    });
    secSettled.forEach((r, i) => {
      if (r.status === 'fulfilled') secondaryResults.push(...r.value);
      else
        sourceErrors.push(
          `${effSecondary[i].endpoint_url}: ${r.reason instanceof Error ? r.reason.message : 'Error'}`
        );
    });

    const reconciled = reconcileExtractedDraws(primaryResults, secondaryResults);
    const coincided = reconciled.filter((r) => r.conciliacion_estado === 'coincide').length;
    const discrepancies = reconciled.filter((r) => r.conciliacion_estado === 'discrepancia').length;
    const singleSource = reconciled.filter((r) => r.conciliacion_estado === 'unico').length;

    res.json({
      ok: true,
      target_date: targetDate,
      extracted: reconciled,
      stats: {
        primary_count: primaryResults.length,
        secondary_count: secondaryResults.length,
        coincided,
        discrepancies,
        single_source: singleSource,
        source_errors: sourceErrors,
      },
      message: `${reconciled.length} sorteos conciliados (${coincided} coinciden en ambas fuentes, ${singleSource} respaldo/única, ${discrepancies} con diferencia).`,
    });
    return;
  }

  const endpointUrl = String(req.body?.endpoint_url || '').trim();
  const tipo = (req.body?.tipo as ApiProviderType) || 'custom_json';
  const apiToken = req.body?.api_token ? String(req.body.api_token) : '';
  const mapping =
    req.body?.mapeo_productos_json && typeof req.body.mapeo_productos_json === 'object'
      ? (req.body.mapeo_productos_json as Record<string, string>)
      : {};

  try {
    const extracted = await fetchExternalApiForProvider({
      endpoint_url: endpointUrl,
      tipo,
      api_token: apiToken,
      mapeo_productos_json: mapping,
      target_date: targetDate,
    });
    res.json({
      ok: true,
      target_date: targetDate,
      extracted,
      message: `${extracted.length} resultado(s) extraído(s) del proveedor.`,
    });
  } catch (err) {
    res.status(400).json({
      error: err instanceof Error ? err.message : 'No se pudo consultar el endpoint externo.',
    });
  }
});

app.post('/api/corporate-config/bulk', async (req, res) => {
  const token = String(
    req.headers['x-mhplay-token'] ||
      String(req.headers.authorization || '').replace(/^Bearer\s+/i, '')
  ).trim();
  if (!token) {
    res.status(401).json({error: 'Sesión no autenticada.'});
    return;
  }
  const b = req.body || {};
  try {
    const result = await callSupabaseRpc('mhplay_bulk_upsert_corporate_config', token, {
      p_banca_id: b.banca_id ? Number(b.banca_id) : null,
      p_listero_id: b.listero_id ? Number(b.listero_id) : null,
      p_agencia_id: b.agencia_id ? Number(b.agencia_id) : null,
      p_product_ids: Array.isArray(b.product_ids) && b.product_ids.length > 0 ? b.product_ids.map(Number) : null,
      p_monedas: Array.isArray(b.monedas) && b.monedas.length > 0 ? b.monedas.map(String) : ['BOLIVARES', 'DOLARES'],
      p_porcentaje: Number(b.porcentaje) || 0,
      p_participa: Number(b.participa) || 0,
      p_limite_minimo: Number(b.limite_minimo) || 0,
      p_venta_fraccion: Number(b.venta_fraccion) || 0,
      p_monto_maximo: Number(b.monto_maximo) || 500000,
      p_limite_tiempo: Number(b.limite_tiempo) || 0,
      p_limite_final: Number(b.limite_final) || 0,
      p_limite_terminal: Number(b.limite_terminal) || 0,
      p_cascade_children: Boolean(b.cascade_children),
    });
    res.json(result);
  } catch (err) {
    res.status(400).json({
      error: err instanceof Error ? err.message : 'No se pudo aplicar la configuración corporativa masiva.',
    });
  }
});

app.put('/api/corporate-config/batch', async (req, res) => {
  const token = String(
    req.headers['x-mhplay-token'] ||
      String(req.headers.authorization || '').replace(/^Bearer\s+/i, '')
  ).trim();
  if (!token) {
    res.status(401).json({error: 'Sesión no autenticada.'});
    return;
  }
  const b = req.body || {};
  try {
    const result = await callSupabaseRpc('mhplay_batch_save_corporate_rows', token, {
      p_banca_id: b.banca_id ? Number(b.banca_id) : null,
      p_listero_id: b.listero_id ? Number(b.listero_id) : null,
      p_agencia_id: b.agencia_id ? Number(b.agencia_id) : null,
      p_rows: Array.isArray(b.rows) ? b.rows : [],
    });
    res.json(result);
  } catch (err) {
    res.status(400).json({
      error: err instanceof Error ? err.message : 'No se pudieron guardar los cambios corporativos.',
    });
  }
});

app.get('/api/downloads/taquilla-win7.zip', (_req, res) => {
  const winformsDir = path.resolve(__dirname, 'taquilla-winforms');
  if (!fs.existsSync(winformsDir)) {
    res.status(404).json({error: 'Paquete .NET Framework no encontrado en el servidor.'});
    return;
  }

  const allowedFiles = [
    'MHplayTaquilla.csproj',
    'App.config',
    'AssemblyInfo.cs',
    'BuildInfo.cs',
    'Program.cs',
    'Models.cs',
    'Theme.cs',
    'ApiClient.cs',
    'ThermalPrinter.cs',
    'UpdateChecker.cs',
    'LoginForm.cs',
    'MainPosForm.cs',
    'MHplay-Taquilla-Setup.iss',
    'COMPILAR-EXE-WINDOWS.bat',
    'LEEME.txt',
    'app.ico',
    'logo.png',
    'update_icon.png',
  ];

  const entries: {name: string; data: Buffer}[] = [];
  for (const filename of allowedFiles) {
    const fullPath = path.join(winformsDir, filename);
    if (fs.existsSync(fullPath)) {
      let data = fs.readFileSync(fullPath);
      if (/\.(bat|cs|csproj|config|txt|ini)$/i.test(filename)) {
        const crlf = data.toString('utf8').replace(/\r?\n/g, '\r\n');
        data = Buffer.from(crlf, 'utf8');
      }
      entries.push({
        name: `MHplay-Taquilla-Win7/${filename}`,
        data,
      });
    }
  }

  const iniContent = [
    '# Configuracion local de MHplay Taquilla (.NET Framework 4.x - Supabase Directo)',
    `ServerUrl=${SUPABASE_URL}`,
    `SupabaseApiKey=${SUPABASE_KEY}`,
    'PrinterName=',
    'UseRawEscPos=true',
    'LastUsername=',
    '',
  ].join('\r\n');

  entries.push({
    name: 'MHplay-Taquilla-Win7/mhplay-config.ini',
    data: Buffer.from(iniContent, 'utf8'),
  });

  const zipBuf = buildZipArchive(entries);
  res.setHeader('Content-Type', 'application/zip');
  res.setHeader('Content-Disposition', 'attachment; filename="MHplay-Taquilla-Win7-11.zip"');
  res.setHeader('Content-Length', String(zipBuf.length));
  res.send(zipBuf);
});

// ============================================================================
// Frontend Serving (Vite Dev Middleware OR Static dist/ in Production)
// ============================================================================
async function startServer() {
  const distDir = path.resolve(__dirname, 'dist');
  const useViteDev = process.env.USE_VITE_DEV === 'true' || !fs.existsSync(path.join(distDir, 'index.html'));

  if (useViteDev) {
    const {createServer} = await import('vite');
    const vite = await createServer({
      server: {
        middlewareMode: true,
        hmr: process.env.DISABLE_HMR !== 'true',
      },
      appType: 'mpa',
    });
    app.use((req, _res, next) => {
      if (req.method === 'GET' && !req.path.startsWith('/api/') && !req.path.includes('.')) {
        if (req.path === '/taquilla' || req.path.startsWith('/taquilla/')) {
          req.url = '/taquilla.html';
        } else if (req.path === '/' || req.path === '/banca' || req.path.startsWith('/banca/')) {
          req.url = '/index.html';
        }
      }
      next();
    });
    app.use(vite.middlewares);
  } else {
    app.use(express.static(distDir));
    app.get(['/taquilla', '/taquilla/*'], (_req, res) => {
      res.sendFile(path.join(distDir, 'taquilla.html'));
    });
    app.get(['/', '/banca', '/banca/*'], (_req, res) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`MHplay escuchando en http://0.0.0.0:${PORT}`);
  });
}

startServer();
