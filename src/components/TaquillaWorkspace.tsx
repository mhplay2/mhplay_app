import React, {useState} from 'react';
import {FileText, LogOut, Settings, Store, Trophy} from 'lucide-react';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  type EffectivePermissions,
  type HierarchyNode,
  type LotteryProduct,
  type PrinterSettings,
  type Ticket,
} from '../shared/animalitos';
import {isCapacitorNative} from '../lib/mobileBridge';
import {PWAInstallButton} from './InstallTaquillaModal';
import {PremiacionPanel} from './PremiacionPanel';
import {PrinterSettingsPanel} from './PrinterSettingsPanel';
import {TaquillaPOS} from './TaquillaPOS';
import {TicketsAndReportsPanel} from './TicketsAndReportsPanel';

type TaquillaTab = 'vender' | 'tickets' | 'resultados' | 'impresora';

interface TaquillaWorkspaceProps {
  currentUser: HierarchyNode;
  permissions?: EffectivePermissions;
  nodes: HierarchyNode[];
  products: LotteryProduct[];
  printerSettings: PrinterSettings;
  refreshSignal: number;
  onPrinterSettingsChange: (next: PrinterSettings) => void;
  onBumpRefresh: () => Promise<void>;
  onSyncCatalog?: () => Promise<void>;
  onPrintTicket: (ticket: Ticket) => void;
  onOpenInstallModal: () => void;
  onLogout: () => void;
}

export const TaquillaWorkspace: React.FC<TaquillaWorkspaceProps> = ({
  currentUser,
  permissions = DEFAULT_EFFECTIVE_PERMISSIONS,
  nodes,
  products,
  printerSettings,
  refreshSignal,
  onPrinterSettingsChange,
  onBumpRefresh,
  onSyncCatalog,
  onPrintTicket,
  onOpenInstallModal,
  onLogout,
}) => {
  const [activeTab, setActiveTab] = useState<TaquillaTab>('vender');

  const tabs: {id: TaquillaTab; label: string; mobileLabel: string; icon: React.ReactNode}[] = [
    {id: 'vender', label: 'Ventas', mobileLabel: 'Vender', icon: <Store className="h-5 w-5" />},
    {id: 'tickets', label: 'Reportes', mobileLabel: 'Reportes', icon: <FileText className="h-5 w-5" />},
    {id: 'resultados', label: 'Resultados', mobileLabel: 'Resultados', icon: <Trophy className="h-5 w-5" />},
    {id: 'impresora', label: 'Herramientas', mobileLabel: 'Ajustes', icon: <Settings className="h-5 w-5" />},
  ];

  return (
    <div className="flex min-h-screen flex-col bg-[#141724] text-slate-100">
      {/* Compact 1-row 3-zone Header */}
      <header className="sticky top-0 z-30 flex h-12 items-center justify-between gap-4 border-b border-white/10 bg-[#1b1f30]/95 px-3 backdrop-blur-md lg:h-auto lg:gap-8 lg:px-5 lg:py-2.5">
        <div className="flex min-w-0 items-center gap-2 shrink-0">
          <img
            src="/assets/aistudio/image_ddb9b366.png"
            alt="MHplay"
            className="h-7 w-7 rounded-lg border border-white/10 object-cover lg:h-8 lg:w-8"
          />
          <span className="max-w-[180px] truncate font-display text-xs font-extrabold tracking-tight text-white sm:max-w-[260px] lg:max-w-none lg:text-sm">
            MHplay · {currentUser.name}
          </span>
        </div>

        {/* Desktop navigation links */}
        <nav className="hidden items-center gap-1 text-sm font-medium lg:flex">
          {tabs.map((tab) => {
            const active = activeTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveTab(tab.id)}
                className={`rounded-md px-3.5 py-2 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                  active
                    ? 'bg-[#2a3047] text-white'
                    : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                }`}
              >
                {tab.label}
              </button>
            );
          })}
        </nav>

        <div className="flex items-center gap-2 shrink-0">
          {!isCapacitorNative() && (
            <div className="hidden lg:block">
              <PWAInstallButton onOpenInstallGuide={onOpenInstallModal} />
            </div>
          )}
          <button
            type="button"
            onClick={onLogout}
            title={`Cerrar sesión (${currentUser.code})`}
            className="inline-flex min-h-[36px] items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1.5 text-xs font-semibold text-slate-200 transition-colors hover:bg-rose-500/20 hover:text-rose-200 whitespace-nowrap shrink-0 lg:px-3"
          >
            <LogOut className="h-3.5 w-3.5" />
            Salir
          </button>
        </div>
      </header>

      <main
        className={`mx-auto w-full max-w-[1440px] flex-1 p-2.5 sm:p-3 lg:p-4 ${
          activeTab === 'vender' ? 'pb-32 lg:pb-4' : 'pb-20 lg:pb-4'
        }`}
      >
        {activeTab === 'vender' && (
          <TaquillaPOS
            currentUser={currentUser}
            permissions={permissions}
            nodes={nodes}
            products={products}
            printerSettings={printerSettings}
            onPrintTicket={onPrintTicket}
            onTicketSold={onBumpRefresh}
            onSyncCatalog={onSyncCatalog}
            onOpenResultsTab={() => setActiveTab('resultados')}
          />
        )}

        {activeTab === 'tickets' && (
          <TicketsAndReportsPanel
            mode="taquilla"
            currentUser={currentUser}
            nodes={nodes}
            products={products}
            permissions={permissions}
            printerSettings={printerSettings}
            onPrintTicket={onPrintTicket}
            refreshSignal={refreshSignal}
          />
        )}

        {activeTab === 'resultados' && (
          <PremiacionPanel
            products={products}
            userRole={currentUser.role}
            onDrawPublished={onBumpRefresh}
          />
        )}

        {activeTab === 'impresora' && (
          <PrinterSettingsPanel
            settings={printerSettings}
            onSettingsChange={onPrinterSettingsChange}
            onTriggerSystemPrint={onPrintTicket}
            agencyName={currentUser.name}
            agencyCode={currentUser.code}
            agencyRazonSocial={currentUser.razon_social}
            agencyRif={currentUser.rif}
            agencyDireccionFiscal={currentUser.direccion_fiscal}
            agencyTelefonoContacto={currentUser.telefono_contacto}
          />
        )}
      </main>

      {/* Mobile Fixed Bottom Navigation Bar */}
      <nav
        aria-label="Navegación principal móvil"
        className="fixed inset-x-0 bottom-0 z-30 grid h-14 grid-cols-4 items-center border-t border-white/10 bg-[#121624]/95 px-1 backdrop-blur-md lg:hidden"
      >
        {tabs.map((tab) => {
          const active = activeTab === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
              onClick={() => setActiveTab(tab.id)}
              className={`flex h-full flex-col items-center justify-center gap-0.5 text-[10px] font-semibold tracking-tight transition-colors whitespace-nowrap ${
                active ? 'text-emerald-400' : 'text-slate-400 hover:text-slate-200'
              }`}
            >
              {tab.icon}
              <span>{tab.mobileLabel}</span>
            </button>
          );
        })}
      </nav>
    </div>
  );
};
