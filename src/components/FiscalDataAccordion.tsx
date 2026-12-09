import React, {useState} from 'react';
import {Building, ChevronDown} from 'lucide-react';

export interface FiscalFormValues {
  razon_social: string;
  rif: string;
  direccion_fiscal: string;
  telefono_contacto: string;
}

export const EMPTY_FISCAL_FORM: FiscalFormValues = {
  razon_social: '',
  rif: '',
  direccion_fiscal: '',
  telefono_contacto: '',
};

interface FiscalDataAccordionProps {
  value: FiscalFormValues;
  onChange: (next: FiscalFormValues) => void;
  defaultOpen?: boolean;
}

export const FiscalDataAccordion: React.FC<FiscalDataAccordionProps> = ({
  value,
  onChange,
  defaultOpen = false,
}) => {
  const hasAnyValue = Boolean(
    value.razon_social.trim() ||
      value.rif.trim() ||
      value.direccion_fiscal.trim() ||
      value.telefono_contacto.trim()
  );
  const [open, setOpen] = useState(defaultOpen || hasAnyValue);

  return (
    <div className="rounded-xl border border-white/12 bg-white/[0.02]">
      <button
        type="button"
        onClick={() => setOpen((prev) => !prev)}
        className="flex w-full items-center justify-between gap-3 px-3.5 py-2.5 text-left transition-colors hover:bg-white/[0.03]"
      >
        <div className="flex items-center gap-2 min-w-0">
          <Building className="h-4 w-4 shrink-0 text-emerald-400" />
          <span className="text-xs font-semibold text-slate-200">
            Datos Fiscales (Opcional)
          </span>
          {hasAnyValue && (
            <span className="rounded border border-emerald-400/30 bg-emerald-500/15 px-1.5 py-0.5 text-[10px] font-medium text-emerald-300">
              Cargados
            </span>
          )}
        </div>
        <ChevronDown
          className={`h-4 w-4 shrink-0 text-slate-400 transition-transform ${
            open ? 'rotate-180' : ''
          }`}
        />
      </button>

      {open && (
        <div className="space-y-3 border-t border-white/10 p-3.5">
          <p className="text-[11px] leading-relaxed text-slate-400">
            Información jurídica opcional para reportes, comprobantes y cabeceras de tickets impresos. Puedes dejar estos campos en blanco si no aplican.
          </p>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Razón Social
              </label>
              <input
                type="text"
                maxLength={120}
                value={value.razon_social}
                onChange={(e) => onChange({...value, razon_social: e.target.value})}
                placeholder="Ej. Inversiones Rugo 2026, C.A."
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                RIF / Documento Fiscal
              </label>
              <input
                type="text"
                maxLength={40}
                value={value.rif}
                onChange={(e) => onChange({...value, rif: e.target.value.toUpperCase()})}
                placeholder="Ej. J-12345678-0 o V-12345678"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
            </div>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Teléfono de Contacto
              </label>
              <input
                type="text"
                maxLength={40}
                value={value.telefono_contacto}
                onChange={(e) => onChange({...value, telefono_contacto: e.target.value})}
                placeholder="Ej. 0414-0000000"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Dirección Fiscal
              </label>
              <input
                type="text"
                maxLength={240}
                value={value.direccion_fiscal}
                onChange={(e) => onChange({...value, direccion_fiscal: e.target.value})}
                placeholder="Ej. Av. Bolívar, Local 12, Centro"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
