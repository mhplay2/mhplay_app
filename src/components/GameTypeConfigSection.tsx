import React from 'react';
import {Dice5, Layers} from 'lucide-react';
import type {Role} from '../shared/animalitos';

export interface GameTypeConfigValues {
  comision_animalitos: string;
  cupo_animalitos: string;
  comision_triples: string;
  cupo_triples: string;
}

export function getDefaultGameTypeConfigForRole(role: Role): GameTypeConfigValues {
  if (role === 'superbanca') {
    return {
      comision_animalitos: '18',
      cupo_animalitos: '500000',
      comision_triples: '18',
      cupo_triples: '500000',
    };
  }
  if (role === 'banca') {
    return {
      comision_animalitos: '10',
      cupo_animalitos: '20000',
      comision_triples: '10',
      cupo_triples: '20000',
    };
  }
  if (role === 'listero') {
    return {
      comision_animalitos: '5',
      cupo_animalitos: '10000',
      comision_triples: '5',
      cupo_triples: '10000',
    };
  }
  return {
    comision_animalitos: '15',
    cupo_animalitos: '5000',
    comision_triples: '15',
    cupo_triples: '5000',
  };
}

export function validateGameTypeConfig(values: GameTypeConfigValues): string | null {
  const comAni = Number(values.comision_animalitos);
  const cupoAni = Number(values.cupo_animalitos);
  const comTri = Number(values.comision_triples);
  const cupoTri = Number(values.cupo_triples);

  if (Number.isNaN(comAni) || comAni < 0 || comAni > 100) {
    return 'La Comisión Animalitos (%) debe estar entre 0 y 100.';
  }
  if (Number.isNaN(cupoAni) || cupoAni < 1) {
    return 'El Cupo / Tope Máximo Animalitos debe ser mayor o igual a 1.';
  }
  if (Number.isNaN(comTri) || comTri < 0 || comTri > 100) {
    return 'La Comisión Triples (%) debe estar entre 0 y 100.';
  }
  if (Number.isNaN(cupoTri) || cupoTri < 1) {
    return 'El Cupo / Tope Máximo Triples debe ser mayor o igual a 1.';
  }
  return null;
}

interface GameTypeConfigSectionProps {
  value: GameTypeConfigValues;
  onChange: (next: GameTypeConfigValues) => void;
  compact?: boolean;
}

export const GameTypeConfigSection: React.FC<GameTypeConfigSectionProps> = ({
  value,
  onChange,
  compact = false,
}) => {
  const inputCls = compact
    ? 'mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25'
    : 'mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25';

  return (
    <div className="space-y-2.5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="text-xs font-semibold text-slate-200">
          Comisiones y Cupos por Tipo de Juego
        </span>
        <span className="text-[11px] text-slate-400">
          Se aplican por defecto a los productos de cada categoría
        </span>
      </div>

      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        {/* Sección Animalitos */}
        <div className="rounded-xl border border-emerald-400/20 bg-emerald-500/[0.04] p-3.5 space-y-2.5">
          <div className="flex items-center gap-2 text-xs font-bold text-emerald-300">
            <Layers className="h-3.5 w-3.5 shrink-0" />
            <span>Animalitos</span>
          </div>

          <div>
            <label className="block text-[11px] font-semibold text-slate-300">
              Comisión Animalitos (%)
            </label>
            <input
              type="number"
              step="0.5"
              min={0}
              max={100}
              required
              value={value.comision_animalitos}
              onChange={(e) => onChange({...value, comision_animalitos: e.target.value})}
              className={inputCls}
            />
          </div>

          <div>
            <label className="block text-[11px] font-semibold text-slate-300">
              Cupo / Tope Máximo Animalitos
            </label>
            <input
              type="number"
              step="1"
              min={1}
              required
              value={value.cupo_animalitos}
              onChange={(e) => onChange({...value, cupo_animalitos: e.target.value})}
              className={inputCls}
            />
          </div>
        </div>

        {/* Sección Triples */}
        <div className="rounded-xl border border-amber-400/20 bg-amber-500/[0.04] p-3.5 space-y-2.5">
          <div className="flex items-center gap-2 text-xs font-bold text-amber-300">
            <Dice5 className="h-3.5 w-3.5 shrink-0" />
            <span>Triples</span>
          </div>

          <div>
            <label className="block text-[11px] font-semibold text-slate-300">
              Comisión Triples (%)
            </label>
            <input
              type="number"
              step="0.5"
              min={0}
              max={100}
              required
              value={value.comision_triples}
              onChange={(e) => onChange({...value, comision_triples: e.target.value})}
              className={inputCls}
            />
          </div>

          <div>
            <label className="block text-[11px] font-semibold text-slate-300">
              Cupo / Tope Máximo Triples
            </label>
            <input
              type="number"
              step="1"
              min={1}
              required
              value={value.cupo_triples}
              onChange={(e) => onChange({...value, cupo_triples: e.target.value})}
              className={inputCls}
            />
          </div>
        </div>
      </div>
    </div>
  );
};
