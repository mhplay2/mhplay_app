import crypto from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';
import type { DecodedIdToken } from 'firebase-admin/auth';
import { and, eq, gt } from 'drizzle-orm';
import { db } from '../db/index.ts';
import { nodes, sessions } from '../db/schema.ts';
import { getOrCreateUser } from '../db/users.ts';
import { adminAuth } from '../lib/firebase-admin.ts';
import type { Role } from '../shared/animalitos.ts';

export interface AuthedNode {
  id: number;
  code: string;
  name: string;
  role: Role;
  parent_id: number | null;
  username: string;
  commission_pct: number;
  max_bet_limit: number;
  active: number;
  created_at: string;
}

export interface AuthRequest extends Request {
  firebaseUser?: DecodedIdToken;
  dbUser?: {
    id: number;
    uid: string;
    email: string;
    node_id: number | null;
  };
  userNode?: AuthedNode;
  sessionTokenHash?: string;
}

export function hashSessionToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

function serializeNode(row: typeof nodes.$inferSelect): AuthedNode {
  return {
    id: row.id,
    code: row.code,
    name: row.name,
    role: row.role as Role,
    parent_id: row.parent_id,
    username: row.username,
    commission_pct: row.commission_pct,
    max_bet_limit: row.max_bet_limit,
    active: row.active,
    created_at: row.created_at instanceof Date ? row.created_at.toISOString() : String(row.created_at),
  };
}

export const requireAuth = async (req: AuthRequest, res: Response, next: NextFunction): Promise<void> => {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    res.status(401).json({ error: 'Sesión no autenticada.' });
    return;
  }

  const token = header.slice(7).trim();
  if (!token) {
    res.status(401).json({ error: 'Token inválido.' });
    return;
  }

  // 1. Try Firebase ID Token (standard web authentication)
  if (token.includes('.')) {
    try {
      const decoded = await adminAuth.verifyIdToken(token);
      req.firebaseUser = decoded;
      const dbUser = await getOrCreateUser(decoded.uid, decoded.email || '');
      req.dbUser = dbUser;

      if (dbUser.node_id) {
        const nodeRows = await db.select().from(nodes).where(eq(nodes.id, dbUser.node_id)).limit(1);
        const nodeRow = nodeRows[0];
        if (nodeRow) {
          if (nodeRow.active !== 1) {
            res.status(403).json({ error: 'Esta cuenta se encuentra suspendida. Contacta a tu supervisor.' });
            return;
          }
          req.userNode = serializeNode(nodeRow);
        }
      }
      next();
      return;
    } catch {
      res.status(401).json({ error: 'Token de Firebase inválido o expirado.' });
      return;
    }
  }

  // 2. Fallback: PostgreSQL operator session token (for desktop MHplay-Taquilla.exe terminal)
  try {
    const tokenHash = hashSessionToken(token);
    const now = new Date();
    const rows = await db
      .select({ node: nodes })
      .from(sessions)
      .innerJoin(nodes, eq(nodes.id, sessions.node_id))
      .where(and(eq(sessions.token_hash, tokenHash), gt(sessions.expires_at, now)))
      .limit(1);

    const match = rows[0];
    if (!match || match.node.active !== 1) {
      res.status(401).json({ error: 'Sesión expirada o usuario inactivo.' });
      return;
    }

    req.userNode = serializeNode(match.node);
    req.sessionTokenHash = tokenHash;
    next();
  } catch (error) {
    console.error('Auth verification failed:', error);
    res.status(500).json({ error: 'Error al validar la sesión.' });
  }
};

export const requireNodeAuth = async (req: AuthRequest, res: Response, next: NextFunction): Promise<void> => {
  await requireAuth(req, res, () => {
    if (!req.userNode) {
      res.status(403).json({ error: 'Tu cuenta aún no está vinculada a un nodo de MHplay.' });
      return;
    }
    next();
  });
};
