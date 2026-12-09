import { relations } from 'drizzle-orm';
import {
  doublePrecision,
  index,
  integer,
  pgTable,
  serial,
  text,
  timestamp,
  uniqueIndex,
} from 'drizzle-orm/pg-core';

export const nodes = pgTable('nodes', {
  id: serial('id').primaryKey(),
  code: text('code').notNull().unique(),
  name: text('name').notNull(),
  role: text('role').notNull(), // 'superbanca' | 'banca' | 'listero' | 'agencia'
  parent_id: integer('parent_id'),
  username: text('username').notNull().unique(),
  password_hash: text('password_hash').notNull(),
  commission_pct: doublePrecision('commission_pct').notNull().default(0),
  max_bet_limit: doublePrecision('max_bet_limit').notNull().default(10000),
  active: integer('active').notNull().default(1),
  razon_social: text('razon_social'),
  rif: text('rif'),
  direccion_fiscal: text('direccion_fiscal'),
  telefono_contacto: text('telefono_contacto'),
  created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
});

export const users = pgTable('users', {
  id: serial('id').primaryKey(),
  uid: text('uid').notNull().unique(),
  email: text('email').notNull(),
  node_id: integer('node_id').references(() => nodes.id, { onDelete: 'set null' }),
  created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
});

export const sessions = pgTable('sessions', {
  token_hash: text('token_hash').primaryKey(),
  node_id: integer('node_id')
    .notNull()
    .references(() => nodes.id, { onDelete: 'cascade' }),
  expires_at: timestamp('expires_at', { withTimezone: true }).notNull(),
  created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
});

export const products = pgTable('products', {
  id: serial('id').primaryKey(),
  code: text('code').notNull().unique(),
  name: text('name').notNull(),
  payout_multiplier: doublePrecision('payout_multiplier').notNull().default(30),
  animal_set: text('animal_set').notNull().default('standard_38'),
  animals_json: text('animals_json').notNull(),
  draw_times_json: text('draw_times_json').notNull(),
  close_minutes_before: integer('close_minutes_before').notNull().default(5),
  min_bet: doublePrecision('min_bet').notNull().default(1),
  max_bet: doublePrecision('max_bet').notNull().default(5000),
  currency: text('currency').notNull().default('Bs.'),
  active: integer('active').notNull().default(1),
  is_default: integer('is_default').notNull().default(0),
  created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
});

export const tickets = pgTable(
  'tickets',
  {
    id: serial('id').primaryKey(),
    serial: text('serial').notNull().unique(),
    verification_code: text('verification_code').notNull(),
    agency_id: integer('agency_id')
      .notNull()
      .references(() => nodes.id),
    listero_id: integer('listero_id').references(() => nodes.id),
    banca_id: integer('banca_id').references(() => nodes.id),
    sold_by_user_id: integer('sold_by_user_id')
      .notNull()
      .references(() => nodes.id),
    currency: text('currency').notNull().default('Bs.'),
    total_amount: doublePrecision('total_amount').notNull(),
    total_prize: doublePrecision('total_prize').notNull().default(0),
    status: text('status').notNull().default('pendiente'),
    paid_at: timestamp('paid_at', { withTimezone: true }),
    paid_by_user_id: integer('paid_by_user_id').references(() => nodes.id),
    voided_at: timestamp('voided_at', { withTimezone: true }),
    void_reason: text('void_reason'),
    created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (table) => ({
    agencyIdx: index('idx_tickets_agency').on(table.agency_id),
    statusIdx: index('idx_tickets_status').on(table.status),
    createdIdx: index('idx_tickets_created').on(table.created_at),
  })
);

export const ticketItems = pgTable(
  'ticket_items',
  {
    id: serial('id').primaryKey(),
    ticket_id: integer('ticket_id')
      .notNull()
      .references(() => tickets.id, { onDelete: 'cascade' }),
    product_id: integer('product_id')
      .notNull()
      .references(() => products.id),
    draw_date: text('draw_date').notNull(),
    draw_time: text('draw_time').notNull(),
    animal_number: text('animal_number').notNull(),
    animal_name: text('animal_name').notNull(),
    amount: doublePrecision('amount').notNull(),
    payout_multiplier: doublePrecision('payout_multiplier').notNull(),
    potential_prize: doublePrecision('potential_prize').notNull(),
    is_winner: integer('is_winner').notNull().default(0),
    prize_amount: doublePrecision('prize_amount').notNull().default(0),
    evaluated: integer('evaluated').notNull().default(0),
  },
  (table) => ({
    lookupIdx: index('idx_ticket_items_lookup').on(table.product_id, table.draw_date, table.draw_time),
    ticketIdx: index('idx_ticket_items_ticket').on(table.ticket_id),
  })
);

export const draws = pgTable(
  'draws',
  {
    id: serial('id').primaryKey(),
    product_id: integer('product_id')
      .notNull()
      .references(() => products.id),
    draw_date: text('draw_date').notNull(),
    draw_time: text('draw_time').notNull(),
    winning_number: text('winning_number').notNull(),
    winning_animal: text('winning_animal').notNull(),
    winning_tickets_count: integer('winning_tickets_count').notNull().default(0),
    total_payout: doublePrecision('total_payout').notNull().default(0),
    published_by_user_id: integer('published_by_user_id')
      .notNull()
      .references(() => nodes.id),
    created_at: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (table) => ({
    uniqueDrawIdx: uniqueIndex('idx_draws_unique_slot').on(table.product_id, table.draw_date, table.draw_time),
  })
);

export const printerSettings = pgTable('printer_settings', {
  node_id: integer('node_id')
    .primaryKey()
    .references(() => nodes.id, { onDelete: 'cascade' }),
  paper_width: text('paper_width').notNull().default('58mm'),
  header_title: text('header_title').notNull().default('MHPLAY'),
  header_subtitle: text('header_subtitle').notNull().default('Taquilla Oficial de Animalitos'),
  footer_note: text('footer_note').notNull().default('Conserve su ticket. Valido por 3 dias.'),
  auto_print: integer('auto_print').notNull().default(1),
  show_qr: integer('show_qr').notNull().default(1),
  copies: integer('copies').notNull().default(1),
});

export const nodesRelations = relations(nodes, ({ many }) => ({
  users: many(users),
  tickets: many(tickets),
}));

export const usersRelations = relations(users, ({ one }) => ({
  node: one(nodes, {
    fields: [users.node_id],
    references: [nodes.id],
  }),
}));

export const ticketsRelations = relations(tickets, ({ many, one }) => ({
  items: many(ticketItems),
  agency: one(nodes, {
    fields: [tickets.agency_id],
    references: [nodes.id],
  }),
}));

export const ticketItemsRelations = relations(ticketItems, ({ one }) => ({
  ticket: one(tickets, {
    fields: [ticketItems.ticket_id],
    references: [tickets.id],
  }),
  product: one(products, {
    fields: [ticketItems.product_id],
    references: [products.id],
  }),
}));
