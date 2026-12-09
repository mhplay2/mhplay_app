import {Capacitor, registerPlugin} from '@capacitor/core';
import {Device} from '@capacitor/device';
import {Share} from '@capacitor/share';
import {
  STATUS_LABELS,
  formatDrawTime12h,
  formatMoney,
  type PrinterSettings,
  type Ticket,
} from '../shared/animalitos';
import {buildEscPosReceipt} from './escpos';

export interface BluetoothPrinterDevice {
  name: string;
  address: string;
  bonded?: boolean;
}

interface BluetoothThermalPlugin {
  getPairedDevices(): Promise<{devices: BluetoothPrinterDevice[]}>;
  printBase64(options: {address: string; data: string}): Promise<{ok: boolean; bytesWritten: number}>;
  testConnection(options: {address: string}): Promise<{ok: boolean; name?: string}>;
}

const BluetoothThermal = registerPlugin<BluetoothThermalPlugin>('BluetoothThermal');

const DEVICE_STORAGE_KEY = 'mhplay_device_id';
const BT_PRINTER_STORAGE_KEY = 'mhplay_bt_printer';

export function isCapacitorNative(): boolean {
  try {
    return Capacitor.isNativePlatform();
  } catch {
    return false;
  }
}

export function isAndroidNative(): boolean {
  try {
    return Capacitor.isNativePlatform() && Capacitor.getPlatform() === 'android';
  } catch {
    return false;
  }
}

export async function getStationDeviceId(): Promise<string> {
  if (isCapacitorNative()) {
    try {
      const info = await Device.getId();
      const rawId = (info?.identifier || '').trim();
      if (rawId) {
        const stableId = `android-${rawId}`;
        try {
          localStorage.setItem(DEVICE_STORAGE_KEY, stableId);
        } catch {
          // ignore storage quota errors
        }
        return stableId;
      }
    } catch {
      // fallback to localStorage below
    }
  }

  let deviceId = '';
  try {
    deviceId = (localStorage.getItem(DEVICE_STORAGE_KEY) || '').trim();
  } catch {
    deviceId = '';
  }
  if (!deviceId) {
    deviceId = 'dev-' + Math.random().toString(36).substring(2) + '-' + Date.now();
    try {
      localStorage.setItem(DEVICE_STORAGE_KEY, deviceId);
    } catch {
      // ignore storage quota errors
    }
  }
  return deviceId;
}

export function getSavedBluetoothPrinter(): BluetoothPrinterDevice | null {
  try {
    const raw = localStorage.getItem(BT_PRINTER_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as BluetoothPrinterDevice;
    if (parsed && parsed.address) {
      return parsed;
    }
    return null;
  } catch {
    return null;
  }
}

export function saveBluetoothPrinter(device: BluetoothPrinterDevice | null): void {
  try {
    if (!device || !device.address) {
      localStorage.removeItem(BT_PRINTER_STORAGE_KEY);
    } else {
      localStorage.setItem(BT_PRINTER_STORAGE_KEY, JSON.stringify(device));
    }
  } catch {
    // ignore storage errors
  }
}

function uint8ArrayToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const sub = bytes.subarray(i, Math.min(i + chunkSize, bytes.length));
    binary += String.fromCharCode(...Array.from(sub));
  }
  return btoa(binary);
}

export async function getPairedBluetoothPrinters(): Promise<BluetoothPrinterDevice[]> {
  if (!isAndroidNative()) {
    return [];
  }
  const res = await BluetoothThermal.getPairedDevices();
  return Array.isArray(res?.devices) ? res.devices : [];
}

export async function testBluetoothPrinter(address: string): Promise<string> {
  if (!isAndroidNative()) {
    throw new Error('La impresión Bluetooth nativa solo está disponible en la app Android.');
  }
  const cleanAddr = address.trim();
  if (!cleanAddr) {
    throw new Error('Selecciona una impresora Bluetooth primero.');
  }
  const res = await BluetoothThermal.testConnection({address: cleanAddr});
  return res?.name || cleanAddr;
}

export async function printTicketViaBluetooth(
  ticket: Ticket,
  settings: PrinterSettings,
  overrideAddress?: string
): Promise<void> {
  if (!isAndroidNative()) {
    throw new Error('La impresión Bluetooth directa solo está disponible en el APK Android.');
  }
  const saved = getSavedBluetoothPrinter();
  const targetAddr = (overrideAddress || saved?.address || '').trim();
  if (!targetAddr) {
    throw new Error(
      'No hay impresora Bluetooth seleccionada. Ve a Herramientas y elige tu impresora emparejada.'
    );
  }

  const payload = buildEscPosReceipt(ticket, settings);
  const b64 = uint8ArrayToBase64(payload);
  const copies = Math.max(1, Math.min(3, Number(settings.copies || 1)));
  for (let i = 0; i < copies; i++) {
    await BluetoothThermal.printBase64({address: targetAddr, data: b64});
  }
}

export function buildWhatsAppTicketText(ticket: Ticket, settings: PrinterSettings): string {
  const lines: string[] = [];
  const headerTitle = (settings.header_title || ticket.agency_name || 'MHPLAY TAQUILLA').trim();
  lines.push(`*${headerTitle}*`);
  if (ticket.agency_razon_social) lines.push(ticket.agency_razon_social);
  if (ticket.agency_rif) lines.push(`RIF: ${ticket.agency_rif}`);
  lines.push(`${ticket.agency_name} (${ticket.agency_code})`);
  lines.push('------------------------');
  lines.push(`*SERIAL:* ${ticket.serial}`);
  lines.push(`*PIN:* ${ticket.verification_code}`);
  lines.push(`*FECHA:* ${(ticket.created_at || '').slice(0, 19)}`);
  lines.push(`*ESTADO:* ${STATUS_LABELS[ticket.status] || ticket.status}`);
  lines.push('------------------------');

  const grouped = new Map<string, Ticket['items']>();
  for (const item of ticket.items || []) {
    const key = `${item.product_name} · ${formatDrawTime12h(item.draw_time)} (${item.draw_date})`;
    const list = grouped.get(key) ?? [];
    list.push(item);
    grouped.set(key, list);
  }

  for (const [groupTitle, items] of grouped.entries()) {
    lines.push(`*${groupTitle}*`);
    for (const item of items) {
      const isMulti =
        (Array.isArray(item.selections) && item.selections.length > 1) ||
        item.game_type_code === 'TRIPLETAS';
      const label = isMulti
        ? `[TRIPLETA] #${item.animal_number}`
        : `#${item.animal_number} ${item.animal_name}`;
      const amtStr = formatMoney(item.amount, ticket.currency);
      const winMark = item.is_winner === 1 ? ' *GANADOR*' : '';
      lines.push(`• ${label} -> ${amtStr}${winMark}`);
    }
  }

  lines.push('------------------------');
  lines.push(`*TOTAL:* ${formatMoney(ticket.total_amount, ticket.currency)}`);
  if (ticket.status === 'pagado') {
    lines.push(`*PREMIO PAGADO:* ${formatMoney(ticket.total_prize, ticket.currency)}`);
  } else if (ticket.status === 'anulado') {
    lines.push('*TICKET ANULADO*');
  }
  if (settings.footer_note) {
    lines.push('');
    lines.push(settings.footer_note);
  }
  return lines.join('\n');
}

export async function shareTicketViaWhatsApp(
  ticket: Ticket,
  settings: PrinterSettings,
  mode: 'whatsapp' | 'system' = 'whatsapp'
): Promise<void> {
  const text = buildWhatsAppTicketText(ticket, settings);

  if (mode === 'system' && isCapacitorNative()) {
    await Share.share({
      title: `Ticket ${ticket.serial}`,
      text,
      dialogTitle: 'Compartir ticket',
    });
    return;
  }

  if (mode === 'whatsapp') {
    const url = `https://wa.me/?text=${encodeURIComponent(text)}`;
    const link = document.createElement('a');
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    return;
  }

  if (typeof navigator !== 'undefined' && typeof navigator.share === 'function') {
    await navigator.share({
      title: `Ticket ${ticket.serial}`,
      text,
    });
    return;
  }

  if (typeof navigator !== 'undefined' && navigator.clipboard) {
    await navigator.clipboard.writeText(text);
  }
}
