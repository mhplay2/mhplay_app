import {
  formatDrawTime12h,
  getShortAnimalName,
  type PrinterSettings,
  type Ticket,
} from '../shared/animalitos';

function sanitizeAscii(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^\x20-\x7E]/g, ' ');
}

function padLine(left: string, right: string, width: number): string {
  const l = sanitizeAscii(left);
  const r = sanitizeAscii(right);
  const space = Math.max(1, width - l.length - r.length);
  if (l.length + r.length >= width) {
    return `${l.slice(0, Math.max(1, width - r.length - 1))} ${r}`;
  }
  return `${l}${' '.repeat(space)}${r}`;
}

function formatEscPosCell(item: Ticket['items'][0], colWidth: number): string {
  const shortName = getShortAnimalName(item.animal_name);
  const left = sanitizeAscii(`#${item.animal_number} ${shortName}`);
  let right = item.amount.toFixed(2);
  if (left.length + 1 + right.length > colWidth && Math.abs(item.amount - Math.round(item.amount)) < 0.001) {
    right = Math.round(item.amount).toString();
  }
  const space = Math.max(1, colWidth - left.length - right.length);
  if (left.length + right.length >= colWidth) {
    return `${left.slice(0, Math.max(1, colWidth - right.length - 1))} ${right}`;
  }
  return `${left}${' '.repeat(space)}${right}`;
}

function formatEscPosRow(
  items: Ticket['items'],
  numCols: number,
  colWidth: number,
  totalWidth: number
): string {
  const sep = ' | ';
  const cellWidth = Math.max(10, Math.floor((totalWidth - (numCols - 1) * sep.length) / numCols));
  const parts: string[] = [];
  for (let i = 0; i < items.length; i++) {
    parts.push(formatEscPosCell(items[i], cellWidth || colWidth));
  }
  return parts.join(sep);
}

/**
 * Generates standard ESC/POS binary bytes for 58mm (32 cols) or 80mm (48 cols)
 * thermal receipt printers (Epson, Star, Bematech, 3nStar, POS-58, POS-80).
 */
export function buildEscPosReceipt(ticket: Ticket, settings: PrinterSettings): Uint8Array {
  const width = settings.paper_width === '80mm' ? 48 : 32;
  const divider = '-'.repeat(width);
  const encoder = new TextEncoder();
  const chunks: Uint8Array[] = [];

  const pushBytes = (...bytes: number[]) => chunks.push(new Uint8Array(bytes));
  const pushText = (line: string) => chunks.push(encoder.encode(`${sanitizeAscii(line)}\n`));

  // ESC @ (Initialize printer)
  pushBytes(0x1b, 0x40);
  // Center align + Bold + Double height
  pushBytes(0x1b, 0x61, 0x01);
  pushBytes(0x1b, 0x45, 0x01);
  pushBytes(0x1d, 0x21, 0x01);
  pushText(settings.header_title || ticket.agency_name);
  // Normal size
  pushBytes(0x1d, 0x21, 0x00);
  pushBytes(0x1b, 0x45, 0x00);
  if (ticket.agency_razon_social) {
    pushText(ticket.agency_razon_social);
  }
  if (ticket.agency_rif) {
    pushText(`RIF: ${ticket.agency_rif}`);
  }
  if (ticket.agency_direccion_fiscal) {
    pushText(ticket.agency_direccion_fiscal);
  }
  if (ticket.agency_telefono_contacto) {
    pushText(`TEL: ${ticket.agency_telefono_contacto}`);
  }
  pushText(`${ticket.agency_name} (${ticket.agency_code})`);
  pushText(divider);

  // Left align
  pushBytes(0x1b, 0x61, 0x00);
  pushText(padLine('SERIAL:', ticket.serial, width));
  pushText(padLine('PIN VERIF.:', ticket.verification_code, width));
  pushText(padLine('FECHA:', ticket.created_at.slice(0, 19), width));
  pushText(padLine('TAQUILLA:', ticket.sold_by_name.slice(0, 18), width));
  pushText(divider);

  // Group items by product + draw_time
  const groups = new Map<string, Ticket['items']>();
  for (const item of ticket.items) {
    const key = `${item.product_name} · ${formatDrawTime12h(item.draw_time)} (${item.draw_date})`;
    const list = groups.get(key) ?? [];
    list.push(item);
    groups.set(key, list);
  }

  const isCompact = (ticket.items?.length ?? 0) >= 3;
  const numCols = width >= 48 ? 3 : 2;
  const colWidth = Math.floor(width / numCols);

  for (const [groupTitle, items] of groups.entries()) {
    pushBytes(0x1b, 0x45, 0x01);
    pushText(groupTitle);
    pushBytes(0x1b, 0x45, 0x00);

    if (isCompact) {
      let rowItems: Ticket['items'] = [];
      for (const item of items) {
        const isMulti =
          (Array.isArray(item.selections) && item.selections.length > 1) ||
          item.game_type_code === 'TRIPLETAS';
        if (isMulti) {
          if (rowItems.length > 0) {
            pushText(formatEscPosRow(rowItems, numCols, colWidth, width));
            rowItems = [];
          }
          const left = `  [TRIPLETA] #${item.animal_number}`;
          const right = `${ticket.currency} ${item.amount.toFixed(2)}`;
          pushText(padLine(left, right, width));
          pushText(`  ${sanitizeAscii(item.animal_name)}`);
        } else {
          rowItems.push(item);
          if (rowItems.length === numCols) {
            pushText(formatEscPosRow(rowItems, numCols, colWidth, width));
            rowItems = [];
          }
        }
      }
      if (rowItems.length > 0) {
        pushText(formatEscPosRow(rowItems, numCols, colWidth, width));
      }
    } else {
      for (const item of items) {
        const left = `  #${item.animal_number} ${item.animal_name}`;
        const right = `${ticket.currency} ${item.amount.toFixed(2)}`;
        pushText(padLine(left, right, width));
      }
    }
  }

  pushText(divider);
  pushBytes(0x1b, 0x45, 0x01);
  pushText(padLine('TOTAL TICKET:', `${ticket.currency} ${ticket.total_amount.toFixed(2)}`, width));
  pushBytes(0x1b, 0x45, 0x00);

  if (ticket.status === 'anulado') {
    pushBytes(0x1b, 0x61, 0x01);
    pushText('*** TICKET ANULADO ***');
  } else if (ticket.status === 'pagado') {
    pushBytes(0x1b, 0x61, 0x01);
    pushText(`*** PAGADO: ${ticket.currency} ${ticket.total_prize.toFixed(2)} ***`);
  }

  pushText(divider);
  pushBytes(0x1b, 0x61, 0x01);
  if (settings.footer_note) {
    pushText(settings.footer_note);
  }
  pushText('\n\n\n');

  // GS V 66 0 (Partial paper cut)
  pushBytes(0x1d, 0x56, 0x42, 0x00);

  const totalLen = chunks.reduce((acc, c) => acc + c.length, 0);
  const out = new Uint8Array(totalLen);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.length;
  }
  return out;
}

interface SerialPortLike {
  open: (options: {baudRate: number}) => Promise<void>;
  close: () => Promise<void>;
  writable: WritableStream<Uint8Array> | null;
}

interface NavigatorWithSerial extends Navigator {
  serial?: {
    requestPort: () => Promise<SerialPortLike>;
  };
}

export function isWebSerialSupported(): boolean {
  return typeof navigator !== 'undefined' && 'serial' in navigator;
}

export async function printViaWebSerial(ticket: Ticket, settings: PrinterSettings): Promise<void> {
  const nav = navigator as NavigatorWithSerial;
  if (!nav.serial) {
    throw new Error(
      'Web Serial no está disponible en este navegador. Usa el botón Imprimir Térmico del sistema.'
    );
  }
  const port = await nav.serial.requestPort();
  await port.open({baudRate: 9600});
  try {
    const writer = port.writable?.getWriter();
    if (!writer) throw new Error('No se pudo abrir escritura hacia la impresora térmica.');
    const payload = buildEscPosReceipt(ticket, settings);
    const copies = Math.max(1, Math.min(3, settings.copies || 1));
    for (let i = 0; i < copies; i++) {
      await writer.write(payload);
    }
    writer.releaseLock();
  } finally {
    await port.close();
  }
}

export function downloadEscPosFile(ticket: Ticket, settings: PrinterSettings): void {
  const bytes = buildEscPosReceipt(ticket, settings);
  const buffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
  const blob = new Blob([buffer], {type: 'application/octet-stream'});
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `${ticket.serial}.escpos`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
}
