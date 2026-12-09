import crypto from 'node:crypto';
import { and, asc, desc, eq, gte, inArray, lte, ne, or, ilike, sql } from 'drizzle-orm';
import { db } from './index.ts';
import {
  draws,
  nodes,
  printerSettings,
  products,
  sessions,
  ticketItems,
  tickets,
} from './schema.ts';
import {
  DEFAULT_LOTTERY_PRODUCTS,
  EXTENDED_77_ANIMALITOS,
  STANDARD_38_ANIMALITOS,
  type AnimalitoEntry,
  type Role,
  type TicketStatus,
} from '../shared/animalitos.ts';
import { hashSessionToken, type AuthedNode } from '../middleware/auth.ts';

export function hashPassword(password: string): string {
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${derived}`;
}

export function verifyPassword(password: string, storedHash: string): boolean {
  const parts = storedHash.split(':');
  if (parts.length !== 2) return false;
  const [salt, keyHex] = parts;
  if (!salt || !keyHex) return false;
  const keyBuf = Buffer.from(keyHex, 'hex');
  const derivedBuf = crypto.scryptSync(password, salt, 64);
  if (keyBuf.length !== derivedBuf.length) return false;
  return crypto.timingSafeEqual(keyBuf, derivedBuf);
}

export function timingSafeCompareText(a: string, b: string): boolean {
  const ha = crypto.createHash('sha256').update(a).digest();
  const hb = crypto.createHash('sha256').update(b).digest();
  return crypto.timingSafeEqual(ha, hb);
}

export function toIso(val: Date | string | null | undefined): string | null {
  if (!val) return null;
  return val instanceof Date ? val.toISOString() : String(val);
}

export function serializeNode(row: typeof nodes.$inferSelect, parentName?: string | null): AuthedNode & { parent_name?: string | null } {
  return {
    id: row.id,
    code: row.code,
    name: row.name,
    role: row.role as Role,
    parent_id: row.parent_id,
    ...(parentName !== undefined ? { parent_name: parentName } : {}),
    username: row.username,
    commission_pct: row.commission_pct,
    max_bet_limit: row.max_bet_limit,
    active: row.active,
    created_at: toIso(row.created_at) || new Date().toISOString(),
  };
}

export function hydrateProduct(row: typeof products.$inferSelect) {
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
    animal_set: row.animal_set as 'standard_38' | 'extended_77' | 'custom',
    animals,
    draw_times,
    close_minutes_before: row.close_minutes_before,
    min_bet: row.min_bet,
    max_bet: row.max_bet,
    currency: row.currency,
    active: row.active,
    is_default: row.is_default,
    created_at: toIso(row.created_at) || new Date().toISOString(),
  };
}

export async function ensureDefaultProductsSeeded(): Promise<void> {
  try {
    const existing = await db.select({ id: products.id }).from(products).limit(1);
    if (existing.length > 0) return;

    const values = DEFAULT_LOTTERY_PRODUCTS.map((seed) => {
      const animals =
        seed.animal_set === 'extended_77' ? EXTENDED_77_ANIMALITOS : STANDARD_38_ANIMALITOS;
      return {
        code: seed.code,
        name: seed.name,
        payout_multiplier: seed.payout_multiplier,
        animal_set: seed.animal_set,
        animals_json: JSON.stringify(animals),
        draw_times_json: JSON.stringify(seed.draw_times),
        close_minutes_before: 5,
        min_bet: 1,
        max_bet: 5000,
        currency: 'Bs.',
        active: 1,
        is_default: 1,
      };
    });

    await db.insert(products).values(values).onConflictDoNothing({ target: products.code });
  } catch (error) {
    console.error('Database query failed in ensureDefaultProductsSeeded:', error);
    throw new Error('No se pudieron inicializar los productos predeterminados.', { cause: error });
  }
}

export async function createOperatorSession(nodeId: number): Promise<string> {
  try {
    const rawToken = crypto.randomBytes(32).toString('hex');
    const tokenHash = hashSessionToken(rawToken);
    const now = new Date();
    const expiresAt = new Date(Date.now() + 1000 * 60 * 60 * 16);

    await db.delete(sessions).where(lte(sessions.expires_at, now));
    await db.insert(sessions).values({
      token_hash: tokenHash,
      node_id: nodeId,
      expires_at: expiresAt,
    });
    return rawToken;
  } catch (error) {
    console.error('Database query failed in createOperatorSession:', error);
    throw new Error('No se pudo crear la sesión operativa.', { cause: error });
  }
}

export async function getSubtreeNodeIds(rootId: number): Promise<number[]> {
  try {
    const allNodes = await db
      .select({ id: nodes.id, parent_id: nodes.parent_id })
      .from(nodes);

    const childrenByParent = new Map<number, number[]>();
    for (const n of allNodes) {
      if (n.parent_id !== null) {
        const list = childrenByParent.get(n.parent_id) ?? [];
        list.push(n.id);
        childrenByParent.set(n.parent_id, list);
      }
    }

    const result: number[] = [];
    const visited = new Set<number>();
    const queue: number[] = [rootId];

    while (queue.length > 0) {
      const current = queue.shift()!;
      if (visited.has(current)) continue;
      visited.add(current);
      result.push(current);
      const children = childrenByParent.get(current) ?? [];
      for (const childId of children) {
        queue.push(childId);
      }
    }
    return result;
  } catch (error) {
    console.error('Database query failed in getSubtreeNodeIds:', error);
    throw new Error('Error al consultar la jerarquía de red.', { cause: error });
  }
}

export async function getAgencyAncestors(
  agencyId: number
): Promise<{ listeroId: number | null; bancaId: number | null }> {
  try {
    let listeroId: number | null = null;
    let bancaId: number | null = null;
    let currentId: number | null = agencyId;

    for (let depth = 0; depth < 6 && currentId !== null; depth++) {
      const rows: { id: number; role: string; parent_id: number | null }[] = await db
        .select({ id: nodes.id, role: nodes.role, parent_id: nodes.parent_id })
        .from(nodes)
        .where(eq(nodes.id, currentId))
        .limit(1);
      const node: { id: number; role: string; parent_id: number | null } | undefined = rows[0];
      if (!node) break;
      if (node.role === 'listero') listeroId = node.id;
      if (node.role === 'banca') bancaId = node.id;
      currentId = node.parent_id;
    }
    return { listeroId, bancaId };
  } catch (error) {
    console.error('Database query failed in getAgencyAncestors:', error);
    throw new Error('Error al consultar los superiores de la agencia.', { cause: error });
  }
}

export async function generateNodeCode(role: Role): Promise<string> {
  const prefixMap: Record<Role, string> = {
    ROLE_MASTER_ADMIN: 'MST',
    ROLE_SUPERBANCA_MAESTRA: 'SBM',
    superbanca: 'SB',
    banca: 'BN',
    listero: 'LS',
    agencia: 'AG',
  };
  const existing = await db.select({ id: nodes.id, code: nodes.code }).from(nodes).where(eq(nodes.role, role));
  const usedCodes = new Set(existing.map((r) => r.code));
  const nextNum = existing.length + 1;
  let candidate = `${prefixMap[role]}-${String(nextNum).padStart(role === 'agencia' ? 3 : 2, '0')}`;
  let bump = 0;
  while (usedCodes.has(candidate)) {
    bump += 1;
    candidate = `${prefixMap[role]}-${String(nextNum + bump).padStart(3, '0')}`;
  }
  return candidate;
}

export async function fetchHydratedTickets(ticketRows: (typeof tickets.$inferSelect)[]) {
  if (ticketRows.length === 0) return [];
  const ticketIds = ticketRows.map((t) => t.id);

  // Fetch related node names & product names safely via Drizzle
  const nodeIds = new Set<number>();
  for (const t of ticketRows) {
    nodeIds.add(t.agency_id);
    nodeIds.add(t.sold_by_user_id);
    if (t.paid_by_user_id) nodeIds.add(t.paid_by_user_id);
  }

  const [relatedNodes, itemRows, allProducts] = await Promise.all([
    db
      .select({ id: nodes.id, name: nodes.name, code: nodes.code })
      .from(nodes)
      .where(inArray(nodes.id, Array.from(nodeIds))),
    db
      .select()
      .from(ticketItems)
      .where(inArray(ticketItems.ticket_id, ticketIds))
      .orderBy(asc(ticketItems.id)),
    db.select({ id: products.id, name: products.name, code: products.code }).from(products),
  ]);

  const nodeMap = new Map(relatedNodes.map((n) => [n.id, n]));
  const productMap = new Map(allProducts.map((p) => [p.id, p]));
  const itemsByTicket = new Map<number, Record<string, unknown>[]>();

  for (const item of itemRows) {
    const prod = productMap.get(item.product_id);
    const list = itemsByTicket.get(item.ticket_id) ?? [];
    list.push({
      ...item,
      product_name: prod?.name ?? 'Lotería',
      product_code: prod?.code ?? 'LOT',
    });
    itemsByTicket.set(item.ticket_id, list);
  }

  return ticketRows.map((row) => {
    const agency = nodeMap.get(row.agency_id);
    const seller = nodeMap.get(row.sold_by_user_id);
    const payer = row.paid_by_user_id ? nodeMap.get(row.paid_by_user_id) : undefined;
    return {
      id: row.id,
      serial: row.serial,
      verification_code: row.verification_code,
      agency_id: row.agency_id,
      agency_name: agency?.name ?? 'Agencia',
      agency_code: agency?.code ?? 'AG',
      listero_id: row.listero_id,
      banca_id: row.banca_id,
      sold_by_user_id: row.sold_by_user_id,
      sold_by_name: seller?.name ?? 'Vendedor',
      currency: row.currency,
      total_amount: row.total_amount,
      total_prize: row.total_prize,
      status: row.status as TicketStatus,
      paid_at: toIso(row.paid_at),
      paid_by_name: payer?.name ?? null,
      voided_at: toIso(row.voided_at),
      void_reason: row.void_reason,
      created_at: toIso(row.created_at) || new Date().toISOString(),
      items: itemsByTicket.get(row.id) ?? [],
    };
  });
}

export async function listTicketsForSubtree(params: {
  subtreeIds: number[];
  status?: string;
  from?: string;
  to?: string;
  agencyId?: number;
  search?: string;
}) {
  try {
    const conditions = [inArray(tickets.agency_id, params.subtreeIds)];

    if (params.status === 'vendidos') {
      conditions.push(ne(tickets.status, 'anulado'));
    } else if (
      params.status &&
      ['pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado'].includes(params.status)
    ) {
      conditions.push(eq(tickets.status, params.status));
    }

    if (params.from && /^\d{4}-\d{2}-\d{2}$/.test(params.from)) {
      conditions.push(gte(sql`(${tickets.created_at} AT TIME ZONE 'UTC')::date`, params.from));
    }
    if (params.to && /^\d{4}-\d{2}-\d{2}$/.test(params.to)) {
      conditions.push(lte(sql`(${tickets.created_at} AT TIME ZONE 'UTC')::date`, params.to));
    }
    if (params.agencyId && params.agencyId > 0 && params.subtreeIds.includes(params.agencyId)) {
      conditions.push(eq(tickets.agency_id, params.agencyId));
    }
    if (params.search) {
      const like = `%${params.search}%`;
      const matchingAgencies = await db
        .select({ id: nodes.id })
        .from(nodes)
        .where(and(inArray(nodes.id, params.subtreeIds), ilike(nodes.name, like)));
      const agencyMatchIds = matchingAgencies.map((a) => a.id);
      if (agencyMatchIds.length > 0) {
        conditions.push(
          or(
            ilike(tickets.serial, like),
            ilike(tickets.verification_code, like),
            inArray(tickets.agency_id, agencyMatchIds)
          )!
        );
      } else {
        conditions.push(or(ilike(tickets.serial, like), ilike(tickets.verification_code, like))!);
      }
    }

    const rows = await db
      .select()
      .from(tickets)
      .where(and(...conditions))
      .orderBy(desc(tickets.id))
      .limit(300);

    return fetchHydratedTickets(rows);
  } catch (error) {
    console.error('Database query failed in listTicketsForSubtree:', error);
    throw new Error('No se pudieron consultar los tickets.', { cause: error });
  }
}

export async function listHydratedDraws(params: { date?: string; productId?: number }) {
  try {
    const conditions = [];
    if (params.date && /^\d{4}-\d{2}-\d{2}$/.test(params.date)) {
      conditions.push(eq(draws.draw_date, params.date));
    }
    if (params.productId && params.productId > 0) {
      conditions.push(eq(draws.product_id, params.productId));
    }

    const rows = await db
      .select({
        draw: draws,
        product_name: products.name,
        product_code: products.code,
        published_by_name: nodes.name,
      })
      .from(draws)
      .innerJoin(products, eq(products.id, draws.product_id))
      .innerJoin(nodes, eq(nodes.id, draws.published_by_user_id))
      .where(conditions.length > 0 ? and(...conditions) : undefined)
      .orderBy(desc(draws.draw_date), desc(draws.draw_time), desc(draws.id))
      .limit(150);

    return rows.map((r) => ({
      id: r.draw.id,
      product_id: r.draw.product_id,
      product_name: r.product_name,
      product_code: r.product_code,
      draw_date: r.draw.draw_date,
      draw_time: r.draw.draw_time,
      winning_number: r.draw.winning_number,
      winning_animal: r.draw.winning_animal,
      winning_tickets_count: r.draw.winning_tickets_count,
      total_payout: r.draw.total_payout,
      published_by_name: r.published_by_name,
      created_at: toIso(r.draw.created_at) || new Date().toISOString(),
    }));
  } catch (error) {
    console.error('Database query failed in listHydratedDraws:', error);
    throw new Error('No se pudieron consultar los sorteos.', { cause: error });
  }
}

export {
  draws,
  nodes,
  printerSettings,
  products,
  sessions,
  ticketItems,
  tickets,
};
