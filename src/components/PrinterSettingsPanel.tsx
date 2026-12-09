import React, {useEffect, useState} from 'react';
import {Bluetooth, Check, Download, MessageCircle, Printer, RefreshCw, Usb} from 'lucide-react';
import {api} from '../lib/api';
import {downloadEscPosFile, isWebSerialSupported, printViaWebSerial} from '../lib/escpos';
import {
  type BluetoothPrinterDevice,
  getPairedBluetoothPrinters,
  getSavedBluetoothPrinter,
  isAndroidNative,
  printTicketViaBluetooth,
  saveBluetoothPrinter,
  shareTicketViaWhatsApp,
  testBluetoothPrinter,
} from '../lib/mobileBridge';
import type {PrinterSettings, Ticket} from '../shared/animalitos';
import {ThermalReceipt} from './ThermalReceipt';

interface PrinterSettingsPanelProps {
  settings: PrinterSettings;
  onSettingsChange: (next: PrinterSettings) => void;
  onTriggerSystemPrint: (ticket: Ticket) => void;
  agencyName: string;
  agencyCode: string;
  agencyRazonSocial?: string | null;
  agencyRif?: string | null;
  agencyDireccionFiscal?: string | null;
  agencyTelefonoContacto?: string | null;
}

export const PrinterSettingsPanel: React.FC<PrinterSettingsPanelProps> = ({
  settings,
  onSettingsChange,
  onTriggerSystemPrint,
  agencyName,
  agencyCode,
  agencyRazonSocial,
  agencyRif,
  agencyDireccionFiscal,
  agencyTelefonoContacto,
}) => {
  const [form, setForm] = useState(settings);
  const [saving, setSaving] = useState(false);
  const [savedNotice, setSavedNotice] = useState(false);
  const [usbStatus, setUsbStatus] = useState<string | null>(null);
  const [btDevices, setBtDevices] = useState<BluetoothPrinterDevice[]>([]);
  const [selectedBt, setSelectedBt] = useState<BluetoothPrinterDevice | null>(() =>
    getSavedBluetoothPrinter()
  );
  const [btLoading, setBtLoading] = useState(false);
  const [btStatus, setBtStatus] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  useEffect(() => {
    setForm(settings);
  }, [settings]);

  const sampleTicket: Ticket = {
    id: 0,
    serial: 'TK-261128-845210',
    verification_code: '492817',
    agency_id: settings.node_id,
    agency_name: agencyName,
    agency_code: agencyCode,
    agency_razon_social: agencyRazonSocial ?? null,
    agency_rif: agencyRif ?? null,
    agency_direccion_fiscal: agencyDireccionFiscal ?? null,
    agency_telefono_contacto: agencyTelefonoContacto ?? null,
    listero_id: null,
    banca_id: null,
    sold_by_user_id: settings.node_id,
    sold_by_name: agencyName,
    currency: 'Bs.',
    total_amount: 190,
    total_prize: 0,
    status: 'pendiente',
    paid_at: null,
    paid_by_name: null,
    voided_at: null,
    void_reason: null,
    created_at: new Date().toISOString().replace('T', ' ').slice(0, 19),
    items: [
      {
        id: 1,
        ticket_id: 0,
        product_id: 1,
        product_name: 'Guácharo Activo',
        product_code: 'GA',
        draw_date: new Date().toISOString().slice(0, 10),
        draw_time: '11:00',
        animal_number: '75',
        animal_name: 'Guácharo',
        amount: 50,
        payout_multiplier: 60,
        potential_prize: 3000,
        is_winner: 0,
        prize_amount: 0,
        evaluated: 0,
      },
      {
        id: 2,
        ticket_id: 0,
        product_id: 2,
        product_name: 'Lotto Activo',
        product_code: 'LA',
        draw_date: new Date().toISOString().slice(0, 10),
        draw_time: '12:00',
        animal_number: '05',
        animal_name: 'León',
        amount: 70,
        payout_multiplier: 30,
        potential_prize: 2100,
        is_winner: 0,
        prize_amount: 0,
        evaluated: 0,
      },
      {
        id: 3,
        ticket_id: 0,
        product_id: 2,
        product_name: 'Lotto Activo',
        product_code: 'LA',
        draw_date: new Date().toISOString().slice(0, 10),
        draw_time: '12:00',
        animal_number: '12',
        animal_name: 'Caballo',
        amount: 30,
        payout_multiplier: 30,
        potential_prize: 900,
        is_winner: 0,
        prize_amount: 0,
        evaluated: 0,
      },
      {
        id: 4,
        ticket_id: 0,
        product_id: 2,
        product_name: 'Lotto Activo',
        product_code: 'LA',
        draw_date: new Date().toISOString().slice(0, 10),
        draw_time: '12:00',
        animal_number: '24',
        animal_name: 'Iguana',
        amount: 40,
        payout_multiplier: 30,
        potential_prize: 1200,
        is_winner: 0,
        prize_amount: 0,
        evaluated: 0,
      },
    ],
  };

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    setSaving(true);
    setSavedNotice(false);
    try {
      const res = await api.savePrinterSettings({
        paper_width: form.paper_width,
        header_title: form.header_title,
        header_subtitle: form.header_subtitle,
        footer_note: form.footer_note,
        auto_print: form.auto_print,
        show_qr: form.show_qr,
        copies: form.copies,
      });
      onSettingsChange(res.settings);
      setSavedNotice(true);
      setTimeout(() => setSavedNotice(false), 2500);
    } finally {
      setSaving(false);
    }
  };

  const handleDirectUsbTest = async () => {
    setUsbStatus(null);
    try {
      await printViaWebSerial(sampleTicket, form);
      setUsbStatus('Prueba enviada correctamente al puerto térmico ESC/POS.');
    } catch (err) {
      setUsbStatus(err instanceof Error ? err.message : 'No se pudo conectar con la impresora USB.');
    }
  };

  const handleLoadBtPrinters = async () => {
    setBtLoading(true);
    setBtStatus(null);
    try {
      const devices = await getPairedBluetoothPrinters();
      setBtDevices(devices);
      if (devices.length === 0) {
        setBtStatus({
          type: 'err',
          text: 'No se encontraron impresoras emparejadas. Empareja tu impresora primero en Ajustes > Bluetooth de Android.',
        });
      } else {
        setBtStatus({
          type: 'ok',
          text: `${devices.length} dispositivo(s) Bluetooth encontrados. Elige tu impresora abajo.`,
        });
      }
    } catch (err) {
      setBtStatus({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudieron consultar dispositivos Bluetooth.',
      });
    } finally {
      setBtLoading(false);
    }
  };

  const handleSelectBtPrinter = (address: string) => {
    if (!address) {
      setSelectedBt(null);
      saveBluetoothPrinter(null);
      return;
    }
    const found =
      btDevices.find((d) => d.address === address) ||
      (selectedBt?.address === address ? selectedBt : {name: address, address});
    setSelectedBt(found);
    saveBluetoothPrinter(found);
    setBtStatus({
      type: 'ok',
      text: `Impresora guardada: ${found.name} (${found.address}).`,
    });
  };

  const handleTestBtPrint = async () => {
    if (!selectedBt?.address) {
      setBtStatus({type: 'err', text: 'Selecciona una impresora Bluetooth primero.'});
      return;
    }
    setBtLoading(true);
    setBtStatus(null);
    try {
      await testBluetoothPrinter(selectedBt.address);
      await printTicketViaBluetooth(sampleTicket, form, selectedBt.address);
      setBtStatus({
        type: 'ok',
        text: `Ticket de prueba impreso correctamente en ${selectedBt.name}.`,
      });
    } catch (err) {
      setBtStatus({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo imprimir por Bluetooth.',
      });
    } finally {
      setBtLoading(false);
    }
  };

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
      <form
        onSubmit={handleSave}
        className="glass-surface space-y-5 rounded-xl border border-white/10 p-6 lg:col-span-7"
      >
        <div className="border-b border-white/10 pb-4">
          <h2 className="font-display text-xl font-bold text-white">
            Estructura de Impresión Térmica
          </h2>
          <p className="mt-1 text-xs text-slate-300">
            Configura el formato de ticket para impresoras térmicas de 58mm o 80mm (USB, Bluetooth o
            controlador del sistema).
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Ancho del papel térmico
            </label>
            <div className="mt-1.5 grid grid-cols-2 gap-1.5 rounded-lg border border-white/10 bg-[#141e28] p-1">
              {(['58mm', '80mm'] as const).map((w) => (
                <button
                  key={w}
                  type="button"
                  onClick={() => setForm((f) => ({...f, paper_width: w}))}
                  className={`rounded-md py-2 text-xs font-semibold transition-colors ${
                    form.paper_width === w
                      ? 'bg-[#283645] text-white shadow-xs'
                      : 'text-slate-400 hover:text-white'
                  }`}
                >
                  Rollo {w}
                </button>
              ))}
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Copias por venta</label>
            <select
              value={form.copies}
              onChange={(e) => setForm((f) => ({...f, copies: Number(e.target.value)}))}
              className="mt-1.5 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
            >
              <option value={1}>1 copia (Cliente)</option>
              <option value={2}>2 copias (Cliente + Taquilla)</option>
              <option value={3}>3 copias</option>
            </select>
          </div>
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-300">
            Encabezado principal
          </label>
          <input
            type="text"
            value={form.header_title}
            onChange={(e) => setForm((f) => ({...f, header_title: e.target.value}))}
            maxLength={60}
            className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
          />
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-300">Subtítulo / Agencia</label>
          <input
            type="text"
            value={form.header_subtitle}
            onChange={(e) => setForm((f) => ({...f, header_subtitle: e.target.value}))}
            maxLength={80}
            className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
          />
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-300">
            Mensaje al pie del ticket
          </label>
          <textarea
            rows={2}
            value={form.footer_note}
            onChange={(e) => setForm((f) => ({...f, footer_note: e.target.value}))}
            maxLength={140}
            className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
          />
        </div>

        <div className="flex flex-col gap-3 border-t border-white/10 pt-4 sm:flex-row sm:items-center sm:justify-between">
          <label className="flex items-center gap-2 text-xs font-medium text-slate-200">
            <input
              type="checkbox"
              checked={form.auto_print === 1}
              onChange={(e) => setForm((f) => ({...f, auto_print: e.target.checked ? 1 : 0}))}
              className="h-4 w-4 rounded border-white/25 bg-[#0b131b] accent-emerald-500"
            />
            Imprimir automáticamente al vender
          </label>
          <label className="flex items-center gap-2 text-xs font-medium text-slate-200">
            <input
              type="checkbox"
              checked={form.show_qr === 1}
              onChange={(e) => setForm((f) => ({...f, show_qr: e.target.checked ? 1 : 0}))}
              className="h-4 w-4 rounded border-white/25 bg-[#0b131b] accent-emerald-500"
            />
            Incluir código de barras de verificación
          </label>
        </div>

        <div className="flex flex-wrap items-center gap-3 pt-2">
          <button
            type="submit"
            disabled={saving}
            className="btn-emerald inline-flex items-center gap-2 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white transition-all disabled:opacity-60 whitespace-nowrap shrink-0"
          >
            {savedNotice ? <Check className="h-4 w-4" /> : null}
            {saving
              ? 'Guardando...'
              : savedNotice
              ? 'Configuración Guardada'
              : 'Guardar Configuración'}
          </button>

          <button
            type="button"
            onClick={() => onTriggerSystemPrint(sampleTicket)}
            className="inline-flex items-center gap-2 rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
          >
            <Printer className="h-4 w-4" />
            Probar Impresión ({form.paper_width})
          </button>

          {isWebSerialSupported() && (
            <button
              type="button"
              onClick={handleDirectUsbTest}
              className="inline-flex items-center gap-2 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <Usb className="h-3.5 w-3.5" />
              ESC/POS Directo USB
            </button>
          )}

          <button
            type="button"
            onClick={() => void shareTicketViaWhatsApp(sampleTicket, form, 'whatsapp')}
            className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 bg-emerald-600/20 px-3 py-2 text-xs font-semibold text-emerald-200 transition-colors hover:bg-emerald-600/35 whitespace-nowrap shrink-0"
          >
            <MessageCircle className="h-3.5 w-3.5" />
            Probar WhatsApp
          </button>

          {!isAndroidNative() && (
            <button
              type="button"
              onClick={() => downloadEscPosFile(sampleTicket, form)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.04] px-3 py-2 text-xs font-medium text-slate-200 transition-colors hover:bg-white/[0.1] whitespace-nowrap shrink-0"
            >
              <Download className="h-3.5 w-3.5" />
              Descargar .escpos
            </button>
          )}
        </div>

        {usbStatus && <p className="text-xs font-medium text-emerald-300">{usbStatus}</p>}

        {isAndroidNative() && (
          <div className="space-y-3 rounded-xl border border-indigo-400/25 bg-[#0b131b]/80 p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <Bluetooth className="h-4 w-4 text-indigo-400" />
                <div>
                  <h3 className="text-xs font-bold text-white">
                    Impresora Térmica Bluetooth (Android ESC/POS)
                  </h3>
                  <p className="text-[11px] text-slate-400">
                    Empareja la impresora en Ajustes de Android y selecciónala aquí.
                  </p>
                </div>
              </div>
              <button
                type="button"
                disabled={btLoading}
                onClick={() => void handleLoadBtPrinters()}
                className="inline-flex items-center gap-1.5 rounded-lg border border-indigo-400/30 bg-indigo-500/20 px-3 py-1.5 text-xs font-semibold text-indigo-200 hover:bg-indigo-500/35 disabled:opacity-60"
              >
                <RefreshCw className={`h-3.5 w-3.5 ${btLoading ? 'animate-spin' : ''}`} />
                Buscar emparejadas
              </button>
            </div>

            <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
              <select
                value={selectedBt?.address || ''}
                onChange={(e) => handleSelectBtPrinter(e.target.value)}
                className="sm:col-span-2 rounded-lg border border-white/15 bg-[#121c27] px-3 py-2 text-xs text-white focus:border-indigo-400 focus:outline-none"
              >
                <option value="">-- Ninguna impresora seleccionada --</option>
                {selectedBt && !btDevices.some((d) => d.address === selectedBt.address) && (
                  <option value={selectedBt.address}>
                    {selectedBt.name} ({selectedBt.address})
                  </option>
                )}
                {btDevices.map((d) => (
                  <option key={d.address} value={d.address}>
                    {d.name} ({d.address})
                  </option>
                ))}
              </select>

              <button
                type="button"
                disabled={btLoading || !selectedBt?.address}
                onClick={() => void handleTestBtPrint()}
                className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-emerald-400/30 bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-500 disabled:opacity-50"
              >
                <Printer className="h-3.5 w-3.5" />
                Probar Bluetooth
              </button>
            </div>

            {btStatus && (
              <p
                className={`text-xs font-medium ${
                  btStatus.type === 'ok' ? 'text-emerald-300' : 'text-amber-300'
                }`}
              >
                {btStatus.text}
              </p>
            )}
          </div>
        )}
      </form>

      <div className="glass-surface rounded-xl border border-white/10 p-6 lg:col-span-5">
        <div className="mb-4 flex items-center justify-between">
          <h3 className="font-display text-sm font-bold text-white">
            Vista Previa del Ticket ({form.paper_width})
          </h3>
          <span className="font-mono text-xs text-slate-400">Monocromático ESC/POS</span>
        </div>
        <div className="rounded-lg border border-white/10 bg-[#0b131b] p-4">
          <ThermalReceipt ticket={sampleTicket} settings={form} />
        </div>
      </div>
    </div>
  );
};
