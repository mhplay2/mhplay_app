import React from 'react';
import {
  STATUS_LABELS,
  TRIPLETA_DRAW_WINDOW,
  formatDrawTime12h,
  getShortAnimalName,
  getTripletaDrawWindow,
  type LotteryProduct,
  type PrinterSettings,
  type Ticket,
} from '../shared/animalitos';

interface ThermalReceiptProps {
  ticket: Ticket | null;
  settings: PrinterSettings;
  products?: LotteryProduct[];
  isPrintMount?: boolean;
}

export const ThermalReceipt: React.FC<ThermalReceiptProps> = ({
  ticket,
  settings,
  products,
  isPrintMount = false,
}) => {
  if (!ticket) return null;

  const grouped = new Map<string, Ticket['items']>();
  for (const item of ticket.items) {
    const key = `${item.product_name} · ${formatDrawTime12h(item.draw_time)} · ${item.draw_date}`;
    const list = grouped.get(key) ?? [];
    list.push(item);
    grouped.set(key, list);
  }

  const widthClass = settings.paper_width === '80mm' ? 'w-[302px]' : 'w-[228px]';
  const isCompact = (ticket.items?.length ?? 0) >= 3;
  const colsClass = settings.paper_width === '80mm' ? 'grid-cols-3' : 'grid-cols-2';

  return (
    <div
      id={isPrintMount ? 'thermal-print-area' : undefined}
      data-paper={settings.paper_width}
      className={`bg-white font-mono text-slate-950 ${widthClass} ${
        isPrintMount
          ? 'hidden print:block'
          : 'mx-auto border border-slate-300 px-3.5 py-4 text-[11px] leading-snug'
      }`}
    >
      <div className="border-b border-dashed border-slate-900 pb-2 text-center">
        <div className="text-sm font-bold tracking-tight">
          {settings.header_title || ticket.agency_name}
        </div>
        {ticket.agency_razon_social && (
          <div className="mt-0.5 text-[10px] font-semibold">{ticket.agency_razon_social}</div>
        )}
        {ticket.agency_rif && (
          <div className="text-[10px] font-semibold">RIF: {ticket.agency_rif}</div>
        )}
        {ticket.agency_direccion_fiscal && (
          <div className="text-[9px] leading-tight">{ticket.agency_direccion_fiscal}</div>
        )}
        {ticket.agency_telefono_contacto && (
          <div className="text-[9px]">TEL: {ticket.agency_telefono_contacto}</div>
        )}
        <div className="mt-0.5 text-[10px]">
          {ticket.agency_name} ({ticket.agency_code})
        </div>
      </div>

      <div className="space-y-0.5 border-b border-dashed border-slate-900 py-2 text-[10px] tabular-nums">
        <div className="flex justify-between gap-2">
          <span>SERIAL:</span>
          <span className="font-bold">{ticket.serial}</span>
        </div>
        <div className="flex justify-between gap-2">
          <span>PIN VERIF.:</span>
          <span className="font-bold">{ticket.verification_code}</span>
        </div>
        <div className="flex justify-between gap-2">
          <span>FECHA:</span>
          <span>{ticket.created_at.slice(0, 19)}</span>
        </div>
        <div className="flex justify-between gap-2">
          <span>OPERADOR:</span>
          <span className="truncate">{ticket.sold_by_name}</span>
        </div>
        <div className="flex justify-between gap-2">
          <span>ESTADO:</span>
          <span className="font-semibold">{STATUS_LABELS[ticket.status]}</span>
        </div>
      </div>

      <div className="space-y-2 border-b border-dashed border-slate-900 py-2">
        {Array.from(grouped.entries()).map(([header, items]) => (
          <div key={header}>
            <div className="text-[10px] font-bold">{header}</div>
            {isCompact ? (
              <div className={`mt-1 grid ${colsClass} gap-x-2 gap-y-1 tabular-nums`}>
                {items.map((item) => {
                  const isMulti =
                    (Array.isArray(item.selections) && item.selections.length > 1) ||
                    item.game_type_code === 'TRIPLETAS';
                  const showTypeBadge =
                    Boolean(item.game_type_code) && item.game_type_code !== 'ANIMALITOS';
                  const typeTag =
                    item.game_type_code === 'TRIPLETAS'
                      ? 'TRIPLETA'
                      : item.game_type_code || '';
                  const prod = products?.find((p) => p.id === item.product_id);
                  const refProd = prod?.producto_referencia_id
                    ? products?.find((p) => p.id === prod.producto_referencia_id) || prod
                    : prod;
                  const winInfo = isMulti
                    ? getTripletaDrawWindow(
                        refProd?.draw_times,
                        item.draw_date,
                        item.draw_time,
                        TRIPLETA_DRAW_WINDOW
                      )
                    : null;

                  if (isMulti) {
                    return (
                      <div
                        key={item.id}
                        className="col-span-full border-b border-dotted border-slate-300 pb-1 text-[10px]"
                      >
                        <div className="flex justify-between gap-1 font-bold">
                          <span>
                            [{typeTag}] #{item.animal_number}
                          </span>
                          <span className="shrink-0">
                            {ticket.currency} {item.amount.toFixed(2)}
                          </span>
                        </div>
                        <div className="text-[9px] leading-tight text-slate-700 break-words">
                          {item.animal_name} ({item.payout_multiplier}x)
                        </div>
                        <div className="text-[8px] font-semibold text-slate-800">
                          Vigencia:{' '}
                          {winInfo
                            ? winInfo.summaryText
                            : `11 sorteos desde ${formatDrawTime12h(item.draw_time)}`}
                        </div>
                      </div>
                    );
                  }

                  const shortName = getShortAnimalName(item.animal_name);
                  return (
                    <div
                      key={item.id}
                      className="flex items-center justify-between border-b border-dotted border-slate-300 pb-0.5 text-[10px] leading-tight"
                    >
                      <span className="truncate pr-1 font-bold">
                        {showTypeBadge && (
                          <span className="mr-0.5 text-[8px] font-semibold">
                            [{typeTag.slice(0, 3)}]
                          </span>
                        )}
                        #{item.animal_number} {shortName}
                        {item.is_winner === 1 ? '*' : ''}
                      </span>
                      <span className="shrink-0 font-semibold font-mono">
                        {item.amount.toFixed(2)}
                      </span>
                    </div>
                  );
                })}
              </div>
            ) : (
              <div className="mt-1 space-y-1 tabular-nums">
                {items.map((item) => {
                  const isMulti =
                    (Array.isArray(item.selections) && item.selections.length > 1) ||
                    item.game_type_code === 'TRIPLETAS';
                  const showTypeBadge =
                    Boolean(item.game_type_code) && item.game_type_code !== 'ANIMALITOS';
                  const typeTag =
                    item.game_type_code === 'TRIPLETAS'
                      ? 'TRIPLETA'
                      : item.game_type_code || '';
                  const prod = products?.find((p) => p.id === item.product_id);
                  const refProd = prod?.producto_referencia_id
                    ? products?.find((p) => p.id === prod.producto_referencia_id) || prod
                    : prod;
                  const winInfo = isMulti
                    ? getTripletaDrawWindow(
                        refProd?.draw_times,
                        item.draw_date,
                        item.draw_time,
                        TRIPLETA_DRAW_WINDOW
                      )
                    : null;
                  return (
                    <div key={item.id} className="text-[11px]">
                      <div className="flex justify-between gap-2">
                        <span className={isMulti ? 'font-bold break-words' : 'truncate'}>
                          {showTypeBadge && (
                            <span className="mr-1 font-bold">[{typeTag}]</span>
                          )}
                          #{item.animal_number}
                          {!isMulti && ` ${item.animal_name}`}
                          {item.is_winner === 1 ? ' *GANO*' : ''}
                        </span>
                        <span className="shrink-0 font-semibold">
                          {ticket.currency} {item.amount.toFixed(2)}
                        </span>
                      </div>
                      {isMulti && (
                        <>
                          <div className="pl-1 text-[9px] leading-tight text-slate-700 break-words">
                            {item.animal_name} ({item.payout_multiplier}x)
                          </div>
                          <div className="pl-1 text-[9px] font-semibold leading-tight text-slate-800 break-words">
                            Vigencia:{' '}
                            {winInfo
                              ? winInfo.summaryText
                              : `11 sorteos desde ${formatDrawTime12h(item.draw_time)}`}
                          </div>
                        </>
                      )}
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        ))}
      </div>

      <div className="space-y-1 border-b border-dashed border-slate-900 py-2 tabular-nums">
        <div className="flex justify-between text-xs font-bold">
          <span>TOTAL JUGADO:</span>
          <span>
            {ticket.currency} {ticket.total_amount.toFixed(2)}
          </span>
        </div>
        {ticket.total_prize > 0 && (
          <div className="flex justify-between text-xs font-bold">
            <span>PREMIO TOTAL:</span>
            <span>
              {ticket.currency} {ticket.total_prize.toFixed(2)}
            </span>
          </div>
        )}
      </div>

      <div className="pt-2 text-center text-[10px]">
        {settings.footer_note || 'Conserve su ticket. Valido por 3 dias.'}
      </div>
    </div>
  );
};
