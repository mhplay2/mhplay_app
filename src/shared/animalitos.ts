export type Role =
  | 'ROLE_MASTER_ADMIN'
  | 'ROLE_SUPERBANCA_MAESTRA'
  | 'superbanca'
  | 'banca'
  | 'listero'
  | 'agencia';

export type TicketStatus = 'pendiente' | 'premiado' | 'pagado' | 'no_premiado' | 'anulado';

export interface AnimalitoEntry {
  number: string;
  name: string;
  multiplier?: number;
  image_url?: string | null;
  has_image?: boolean;
}

export interface HierarchyNode {
  id: number;
  code: string;
  name: string;
  role: Role;
  parent_id: number | null;
  parent_name?: string | null;
  username: string;
  commission_pct: number;
  max_bet_limit: number;
  comision_animalitos?: number;
  cupo_animalitos?: number;
  comision_triples?: number;
  cupo_triples?: number;
  comision_tripletas?: number;
  cupo_tripletas?: number;
  active: number;
  device_id?: string | null;
  locked_at?: string | null;
  razon_social?: string | null;
  rif?: string | null;
  direccion_fiscal?: string | null;
  telefono_contacto?: string | null;
  premiacion_bloqueada?: boolean;
  created_at: string;
}

export type AnimalSet =
  | 'standard_38'
  | 'mega_40'
  | 'extended_77'
  | 'centena_100'
  | 'selva_103'
  | 'loto_chaima_57'
  | 'guacharito_101'
  | 'custom'
  | 'triple_1000'
  | 'terminal_100'
  | (string & {});

export type GameNumberFormat = 'animalito_2d' | 'triple_3d' | 'dos_digitos' | 'libre';
export type GameEvaluationMode = 'exacto' | 'terminal_2d' | 'conjunto_sorteos_dia';

export interface GameTypeDefinition {
  id: number;
  code: string;
  name: string;
  description: string;
  selecciones_por_jugada: number;
  orden_importa: boolean;
  permite_repetidos: boolean;
  formato_numero: GameNumberFormat;
  conjunto_elementos: string;
  modo_evaluacion: GameEvaluationMode;
  multiplicador_defecto: number;
  comision_base_pct: number;
  cupo_base_max: number;
  activo: boolean;
  es_sistema: boolean;
  created_at?: string;
}

export const DEFAULT_SYSTEM_GAME_TYPES: GameTypeDefinition[] = [
  {
    id: 1,
    code: 'ANIMALITOS',
    name: 'Animalitos',
    description: 'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–75).',
    selecciones_por_jugada: 1,
    orden_importa: false,
    permite_repetidos: false,
    formato_numero: 'animalito_2d',
    conjunto_elementos: 'standard_38',
    modo_evaluacion: 'exacto',
    multiplicador_defecto: 30,
    comision_base_pct: 15,
    cupo_base_max: 5000,
    activo: true,
    es_sistema: true,
  },
  {
    id: 2,
    code: 'TRIPLES',
    name: 'Triples (000–999)',
    description: 'Apuesta directa de 3 dígitos (000 a 999) por sorteo.',
    selecciones_por_jugada: 1,
    orden_importa: true,
    permite_repetidos: false,
    formato_numero: 'triple_3d',
    conjunto_elementos: 'triple_1000',
    modo_evaluacion: 'exacto',
    multiplicador_defecto: 600,
    comision_base_pct: 15,
    cupo_base_max: 5000,
    activo: true,
    es_sistema: true,
  },
  {
    id: 3,
    code: 'TRIPLETAS',
    name: 'Tripletas (3 Selecciones)',
    description:
      'Combinación de 3 números/animalitos distintos; válida por 11 sorteos consecutivos desde el sorteo seleccionado.',
    selecciones_por_jugada: 3,
    orden_importa: false,
    permite_repetidos: false,
    formato_numero: 'animalito_2d',
    conjunto_elementos: 'standard_38',
    modo_evaluacion: 'conjunto_sorteos_dia',
    multiplicador_defecto: 50,
    comision_base_pct: 15,
    cupo_base_max: 2000,
    activo: true,
    es_sistema: true,
  },
  {
    id: 4,
    code: 'TERMINALES',
    name: 'Terminales (00–99)',
    description: 'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.',
    selecciones_por_jugada: 1,
    orden_importa: true,
    permite_repetidos: false,
    formato_numero: 'dos_digitos',
    conjunto_elementos: 'terminal_100',
    modo_evaluacion: 'terminal_2d',
    multiplicador_defecto: 60,
    comision_base_pct: 15,
    cupo_base_max: 5000,
    activo: true,
    es_sistema: true,
  },
];

export interface LotteryProduct {
  id: number;
  code: string;
  name: string;
  payout_multiplier: number;
  animal_set: AnimalSet;
  animals: AnimalitoEntry[];
  draw_times: string[];
  close_minutes_before: number;
  min_bet: number;
  max_bet: number;
  currency: string;
  active: number;
  is_default: number;
  auto_premiar_api?: boolean;
  tipo_juego_id?: number | null;
  game_type_code?: string;
  game_type_name?: string;
  selecciones_por_jugada?: number;
  orden_importa?: boolean;
  permite_repetidos?: boolean;
  formato_numero?: GameNumberFormat;
  modo_evaluacion?: GameEvaluationMode;
  comision_base_pct?: number;
  cupo_base_max?: number;
  producto_referencia_id?: number | null;
  producto_referencia_nombre?: string | null;
  created_at: string;
}

export interface TicketItem {
  id: number;
  ticket_id: number;
  product_id: number;
  product_name: string;
  product_code: string;
  game_type_code?: string;
  game_type_name?: string;
  selections?: string[];
  hits?: string[];
  draw_date: string;
  draw_time: string;
  animal_number: string;
  animal_name: string;
  amount: number;
  payout_multiplier: number;
  potential_prize: number;
  is_winner: number;
  prize_amount: number;
  evaluated: number;
}

export interface Ticket {
  id: number;
  serial: string;
  verification_code: string;
  agency_id: number;
  agency_name: string;
  agency_code: string;
  agency_razon_social?: string | null;
  agency_rif?: string | null;
  agency_direccion_fiscal?: string | null;
  agency_telefono_contacto?: string | null;
  listero_id: number | null;
  banca_id: number | null;
  sold_by_user_id: number;
  sold_by_name: string;
  currency: string;
  total_amount: number;
  total_prize: number;
  status: TicketStatus;
  paid_at: string | null;
  paid_by_name: string | null;
  voided_at: string | null;
  void_reason: string | null;
  created_at: string;
  items: TicketItem[];
}

export interface DrawResult {
  id: number;
  product_id: number;
  product_name: string;
  product_code: string;
  draw_date: string;
  draw_time: string;
  winning_number: string;
  winning_animal: string;
  winning_tickets_count: number;
  total_payout: number;
  published_by_name: string;
  created_at: string;
}

export interface PrinterSettings {
  node_id: number;
  paper_width: '58mm' | '80mm';
  header_title: string;
  header_subtitle: string;
  footer_note: string;
  auto_print: number;
  show_qr: number;
  copies: number;
}

export interface TopeJugada {
  id: number;
  nodo_id: number | null;
  nodo_nombre: string | null;
  nodo_rol: Role | null;
  producto_id: number | null;
  producto_nombre: string | null;
  producto_codigo?: string | null;
  conjunto_animales?: AnimalSet | null;
  numero_animal: string | null;
  moneda: string;
  porcentaje: number;
  participa: number;
  limite_minimo: number;
  venta_fraccion: number;
  monto_maximo: number;
  limite_tiempo: number;
  limite_final: number;
  limite_terminal: number;
  activo: boolean;
  created_at: string;
}

export interface CorporateConfigRowPayload {
  producto_id: number;
  moneda: string;
  porcentaje: number;
  participa: number;
  limite_minimo: number;
  venta_fraccion: number;
  monto_maximo: number;
  limite_tiempo: number;
  limite_final: number;
  limite_terminal: number;
}

export interface CorporateBulkResponse {
  ok: boolean;
  target_node_id: number | null;
  updated_count: number;
  clamped_count: number;
  sync_applied?: boolean;
  synced_commission_pct?: number | null;
  synced_max_bet_limit?: number | null;
}

export interface CupoRuleStatus {
  tope_id: number;
  nodo_id: number | null;
  nodo_nombre: string | null;
  nodo_rol: Role | null;
  producto_id: number | null;
  producto_nombre: string | null;
  producto_codigo: string | null;
  conjunto_animales: AnimalSet | null;
  numero_animal: string | null;
  monto_maximo: number;
  pico_vendido: number;
  pico_detalle: string | null;
  total_vendido_dia: number;
  porcentaje_pico: number;
}

export interface CupoHotPlay {
  producto_id: number;
  producto_nombre: string;
  producto_codigo: string;
  conjunto_animales: AnimalSet;
  hora_sorteo: string;
  numero_animal: string;
  nombre_animal: string;
  vendido_red: number;
  cupo_mi_nivel: number;
  disponible: number;
  porcentaje: number;
}

export interface CuposStatusResponse {
  date: string;
  rules: CupoRuleStatus[];
  hot_plays: CupoHotPlay[];
}

export interface HierarchyReportRow {
  node_id: number;
  code: string;
  name: string;
  role: Role;
  commission_pct: number;
  razon_social?: string | null;
  rif?: string | null;
  direccion_fiscal?: string | null;
  telefono_contacto?: string | null;
  tickets_sold: number;
  tickets_pending: number;
  tickets_won: number;
  tickets_paid: number;
  tickets_voided: number;
  gross_sales: number;
  commission_amount: number;
  prizes_generated: number;
  prizes_paid: number;
  prizes_unpaid: number;
  net_balance: number;
}

export interface ProductReportRow {
  product_id: number;
  code: string;
  name: string;
  game_type_code?: string;
  game_type_name?: string;
  plays_count: number;
  gross_sales: number;
  prizes_generated: number;
  net_balance: number;
}

export interface SalesReportResponse {
  from: string;
  to: string;
  summary: {
    tickets_sold: number;
    tickets_pending: number;
    tickets_won: number;
    tickets_paid: number;
    tickets_voided: number;
    gross_sales: number;
    total_commission: number;
    prizes_generated: number;
    prizes_paid: number;
    prizes_unpaid: number;
    net_profit: number;
  };
  by_node: HierarchyReportRow[];
  by_product: ProductReportRow[];
}

export type RbacManageableRole = 'superbanca' | 'banca' | 'listero';

export type RbacPermissionKey =
  | 'mod_jerarquia'
  | 'mod_premiacion'
  | 'mod_productos'
  | 'mod_reportes'
  | 'act_crear_nodos'
  | 'act_suspender_nodos'
  | 'act_liberar_estacion'
  | 'act_config_corporativa'
  | 'act_monitor_cupos'
  | 'act_publicar_resultados'
  | 'act_gestionar_productos'
  | 'act_pagar_ticket'
  | 'act_anular_ticket'
  | 'act_vender_dolares'
  | 'rep_exportar_csv'
  | 'rep_ver_comisiones'
  | 'rep_ver_utilidad';

export type EffectivePermissions = Record<RbacPermissionKey, boolean>;

export const DEFAULT_EFFECTIVE_PERMISSIONS: EffectivePermissions = {
  mod_jerarquia: true,
  mod_premiacion: true,
  mod_productos: true,
  mod_reportes: true,
  act_crear_nodos: true,
  act_suspender_nodos: true,
  act_liberar_estacion: true,
  act_config_corporativa: true,
  act_monitor_cupos: true,
  act_publicar_resultados: true,
  act_gestionar_productos: true,
  act_pagar_ticket: true,
  act_anular_ticket: true,
  act_vender_dolares: true,
  rep_exportar_csv: true,
  rep_ver_comisiones: true,
  rep_ver_utilidad: true,
};

export interface RbacCatalogItem {
  key: RbacPermissionKey;
  category: 'Módulos' | 'Red y Hardware' | 'Operación y Cupos' | 'Reportes y Campos';
  label: string;
  description: string;
}

export const RBAC_PERMISSION_CATALOG: RbacCatalogItem[] = [
  {key: 'mod_jerarquia', category: 'Módulos', label: 'Módulo Red Jerárquica', description: 'Ver sección de estructura de red'},
  {key: 'mod_premiacion', category: 'Módulos', label: 'Módulo Premiación', description: 'Ver historial y pizarra de resultados'},
  {key: 'mod_productos', category: 'Módulos', label: 'Módulo Productos', description: 'Acceso al catálogo de loterías'},
  {key: 'mod_reportes', category: 'Módulos', label: 'Módulo Reportes', description: 'Acceso a reportes consolidados y tickets'},
  {key: 'act_crear_nodos', category: 'Red y Hardware', label: 'Crear Cuentas en Red', description: 'Botones para crear Bancas, Listeros o Agencias'},
  {key: 'act_suspender_nodos', category: 'Red y Hardware', label: 'Suspender / Reactivar', description: 'Bloquear o reactivar nodos subordinados'},
  {key: 'act_liberar_estacion', category: 'Red y Hardware', label: 'Liberar Estación (Hardware)', description: 'Desvincular equipo registrado en taquillas'},
  {key: 'act_config_corporativa', category: 'Operación y Cupos', label: 'Configuración Corporativa y Cupos', description: 'Editar porcentajes, participa y cupos por producto'},
  {key: 'act_monitor_cupos', category: 'Operación y Cupos', label: 'Monitor de Cupos en Vivo', description: 'Ver barras de consumo y jugadas calientes'},
  {key: 'act_publicar_resultados', category: 'Operación y Cupos', label: 'Publicar Resultados', description: 'Cargar ganador oficial y liquidar premios'},
  {key: 'act_gestionar_productos', category: 'Operación y Cupos', label: 'Crear / Editar Productos', description: 'Modificar multiplicadores, horarios y estado'},
  {key: 'act_pagar_ticket', category: 'Operación y Cupos', label: 'Pagar Tickets Premiados', description: 'Botón Pagar / Confirmar Pago de Premio'},
  {key: 'act_anular_ticket', category: 'Operación y Cupos', label: 'Anular Tickets', description: 'Botón Anular en tickets pendientes'},
  {key: 'act_vender_dolares', category: 'Operación y Cupos', label: 'Vender en Dólares ($ USD)', description: 'Permite seleccionar $ USD y emitir tickets en dólares en taquilla'},
  {key: 'rep_exportar_csv', category: 'Reportes y Campos', label: 'Exportar CSV', description: 'Botón de descarga de reporte consolidado'},
  {key: 'rep_ver_comisiones', category: 'Reportes y Campos', label: 'Ver Comisiones', description: 'Tarjeta y columna de comisiones en reportes'},
  {key: 'rep_ver_utilidad', category: 'Reportes y Campos', label: 'Ver Utilidad / Balance Neto', description: 'Tarjeta de utilidad neta y balance en tabla'},
];

export interface RbacPermissionRow {
  id: number;
  rol: RbacManageableRole;
  permiso_key: RbacPermissionKey;
  habilitado: boolean;
  orden_jerarquia: number;
  updated_at: string;
}

export interface MasterRiskMonitorRow {
  product_id: number;
  product_name: string;
  product_code: string;
  animal_set: AnimalSet;
  numero_animal: string;
  nombre_animal: string;
  plays_count: number;
  tickets_count: number;
  total_bet: number;
  potential_payout: number;
  global_limit: number | null;
  saturation_pct: number | null;
}

export interface MasterRiskMonitorResponse {
  date: string;
  total_bet_red: number;
  total_potential_payout: number;
  rows: MasterRiskMonitorRow[];
}

export interface MasterRiskLimit {
  id: number;
  producto_id: number | null;
  producto_nombre: string | null;
  producto_codigo: string | null;
  nodo_id: number | null;
  nodo_nombre: string | null;
  nodo_rol: Role | null;
  numero_animal: string;
  monto_maximo: number;
  activo: boolean;
  updated_at: string;
}

export type ConciliacionEstado = 'unico' | 'coincide' | 'discrepancia' | 'manual';

export interface MasterDrawResult extends DrawResult {
  origen: 'manual' | 'api';
  conciliacion_estado?: ConciliacionEstado;
  fuente_secundaria?: string | null;
  numero_secundario?: string | null;
  provider_id: number | null;
  provider_name: string | null;
  editado_by_name: string | null;
  editado_at: string | null;
}

export interface ExtractedDrawItem {
  external_key: string;
  product_code: string;
  draw_date: string;
  draw_time: string;
  winning_number: string;
  animal_name?: string;
  source_name?: string;
  provider_id?: number | null;
  conciliacion_estado?: ConciliacionEstado;
  fuente_secundaria?: string;
  numero_secundario?: string;
  raw_snippet?: string;
}

export type ApiProviderType = 'tuazar' | 'loteriadehoy' | 'custom_json' | 'scraping';

export interface ApiProvider {
  id: number;
  nombre: string;
  tipo: ApiProviderType;
  endpoint_url: string;
  api_token: string;
  intervalo_minutos: number;
  mapeo_productos_json: Record<string, string>;
  activo: boolean;
  ultimo_sync_at: string | null;
  ultimo_estado: string | null;
  ultimo_detalle: string | null;
  created_at: string;
}

export interface MasterSuperbanca {
  id: number;
  usuario_id: number;
  code: string;
  name: string;
  username: string;
  credit_limit: number;
  currency: string;
  active: boolean;
  premiacion_bloqueada?: boolean;
  comision_animalitos?: number;
  cupo_animalitos?: number;
  comision_triples?: number;
  cupo_triples?: number;
  razon_social?: string | null;
  rif?: string | null;
  direccion_fiscal?: string | null;
  telefono_contacto?: string | null;
  bancas_count: number;
  listeros_count: number;
  agencias_count: number;
  created_at: string;
}

export interface MasterSuperbancaProductSummary {
  superbanca_id: number;
  code: string;
  name: string;
  active: boolean;
  total_products: number;
  enabled_products: number;
}

export interface MasterSuperbancaProductItem {
  product_id: number;
  code: string;
  name: string;
  payout_multiplier: number;
  global_active: boolean;
  game_type_code: string;
  game_type_name: string;
  draw_times_count: number;
  enabled: boolean;
  updated_at: string | null;
}

export interface MasterSuperbancaProductsResponse {
  superbanca_id: number | null;
  summaries: MasterSuperbancaProductSummary[];
  products: MasterSuperbancaProductItem[];
}

export interface BancaProductSummary {
  banca_id: number;
  superbanca_id: number | null;
  superbanca_name: string | null;
  code: string;
  name: string;
  active: boolean;
  total_products: number;
  enabled_products: number;
}

export interface BancaProductItem {
  product_id: number;
  code: string;
  name: string;
  payout_multiplier: number;
  global_active: boolean;
  superbanca_enabled: boolean;
  game_type_code: string;
  game_type_name: string;
  draw_times_count: number;
  enabled: boolean;
  updated_at: string | null;
}

export interface BancaProductsResponse {
  banca_id: number | null;
  summaries: BancaProductSummary[];
  products: BancaProductItem[];
}

export interface MasterMaestraAccount {
  usuario_id: number;
  code: string;
  name: string;
  username: string;
  active: boolean;
  acceso_todas: boolean;
  superbancas: {id: number; code: string; name: string}[];
  created_at: string;
}

export interface MaestraSalesReportResponse {
  from: string;
  to: string;
  acceso_todas: boolean;
  assigned_superbancas: {
    id: number;
    code: string;
    name: string;
    currency: string;
    active: boolean;
  }[];
  summary: {
    tickets_sold: number;
    gross_sales: number;
    total_commission: number;
    prizes_generated: number;
    net_profit: number;
    avg_ticket: number;
  };
  by_superbanca: {
    superbanca_id: number;
    code: string;
    name: string;
    currency: string;
    razon_social?: string | null;
    rif?: string | null;
    direccion_fiscal?: string | null;
    telefono_contacto?: string | null;
    bancas_count: number;
    tickets_sold: number;
    gross_sales: number;
    commission_amount: number;
    prizes_generated: number;
    net_profit: number;
    avg_ticket: number;
  }[];
  by_banca: {
    banca_id: number;
    code: string;
    name: string;
    superbanca_id: number;
    superbanca_name: string;
    razon_social?: string | null;
    rif?: string | null;
    direccion_fiscal?: string | null;
    telefono_contacto?: string | null;
    tickets_sold: number;
    gross_sales: number;
    commission_amount: number;
    prizes_generated: number;
    net_profit: number;
    avg_ticket: number;
  }[];
  by_product: {
    product_id: number;
    code: string;
    name: string;
    plays_count: number;
    gross_sales: number;
    prizes_generated: number;
    net_profit: number;
  }[];
}

export const ROLE_LABELS: Record<Role, string> = {
  ROLE_MASTER_ADMIN: 'Máster Global',
  ROLE_SUPERBANCA_MAESTRA: 'Superbanca Maestra (Solo Ventas)',
  superbanca: 'Superbanca',
  banca: 'Banca',
  listero: 'Listero',
  agencia: 'Agencia / Taquilla',
};

export const STATUS_LABELS: Record<TicketStatus, string> = {
  pendiente: 'Pendiente',
  premiado: 'Premiado',
  pagado: 'Pagado',
  no_premiado: 'No premiado',
  anulado: 'Anulado',
};

export const STANDARD_38_ANIMALITOS: AnimalitoEntry[] = [
  {number: '0', name: 'Delfín'},
  {number: '00', name: 'Ballena'},
  {number: '01', name: 'Carnero'},
  {number: '02', name: 'Toro'},
  {number: '03', name: 'Ciempiés'},
  {number: '04', name: 'Alacrán'},
  {number: '05', name: 'León'},
  {number: '06', name: 'Rana'},
  {number: '07', name: 'Perico'},
  {number: '08', name: 'Ratón'},
  {number: '09', name: 'Águila'},
  {number: '10', name: 'Tigre'},
  {number: '11', name: 'Gato'},
  {number: '12', name: 'Caballo'},
  {number: '13', name: 'Mono'},
  {number: '14', name: 'Paloma'},
  {number: '15', name: 'Zorro'},
  {number: '16', name: 'Oso'},
  {number: '17', name: 'Pavo'},
  {number: '18', name: 'Burro'},
  {number: '19', name: 'Chivo'},
  {number: '20', name: 'Cochino'},
  {number: '21', name: 'Gallo'},
  {number: '22', name: 'Camello'},
  {number: '23', name: 'Cebra'},
  {number: '24', name: 'Iguana'},
  {number: '25', name: 'Gallina'},
  {number: '26', name: 'Vaca'},
  {number: '27', name: 'Perro'},
  {number: '28', name: 'Zamuro'},
  {number: '29', name: 'Elefante'},
  {number: '30', name: 'Caimán'},
  {number: '31', name: 'Lapa'},
  {number: '32', name: 'Ardilla'},
  {number: '33', name: 'Pescado'},
  {number: '34', name: 'Venado'},
  {number: '35', name: 'Jirafa'},
  {number: '36', name: 'Culebra'},
];

export const EXTENDED_77_ANIMALITOS: AnimalitoEntry[] = [
  ...STANDARD_38_ANIMALITOS,
  {number: '37', name: 'Hormiga'},
  {number: '38', name: 'Escorpión'},
  {number: '39', name: 'Conejo'},
  {number: '40', name: 'Avispa'},
  {number: '41', name: 'Canguro'},
  {number: '42', name: 'Tucán'},
  {number: '43', name: 'Mariposa'},
  {number: '44', name: 'Chigüire'},
  {number: '45', name: 'Garza'},
  {number: '46', name: 'Puma'},
  {number: '47', name: 'Pavo Real'},
  {number: '48', name: 'Puercoespín'},
  {number: '49', name: 'Pereza'},
  {number: '50', name: 'Canario'},
  {number: '51', name: 'Pelícano'},
  {number: '52', name: 'Pulpo'},
  {number: '53', name: 'Caracol'},
  {number: '54', name: 'Grillo'},
  {number: '55', name: 'Oso Hormiguero'},
  {number: '56', name: 'Tiburón'},
  {number: '57', name: 'Pato'},
  {number: '58', name: 'Ciervo'},
  {number: '59', name: 'Pantera'},
  {number: '60', name: 'Camaleón'},
  {number: '61', name: 'Panda'},
  {number: '62', name: 'Cachicamo'},
  {number: '63', name: 'Cangrejo'},
  {number: '64', name: 'Gavilán'},
  {number: '65', name: 'Araña'},
  {number: '66', name: 'Lobo'},
  {number: '67', name: 'Avestruz'},
  {number: '68', name: 'Jaguar'},
  {number: '69', name: 'Nutria'},
  {number: '70', name: 'Bisonte'},
  {number: '71', name: 'Guacamaya'},
  {number: '72', name: 'Gorila'},
  {number: '73', name: 'Hipopótamo'},
  {number: '74', name: 'Turpial'},
  {number: '75', name: 'Guácharo'},
];

export const MEGA_40_ANIMALITOS: AnimalitoEntry[] = [
  ...STANDARD_38_ANIMALITOS,
  {number: '37', name: 'Hormiga'},
  {number: '38', name: 'Búho'},
  {number: '39', name: 'Conejo'},
  {number: '40', name: 'Avispa'},
];

export const CENTENA_100_ANIMALITOS: AnimalitoEntry[] = [
  ...EXTENDED_77_ANIMALITOS,
  {number: '76', name: 'Gallo Negro'},
  {number: '77', name: 'León Blanco'},
  {number: '78', name: 'Gavilán Real'},
  {number: '79', name: 'Fénix'},
  {number: '80', name: 'Murciélago'},
  {number: '81', name: 'Pelícano Real'},
  {number: '82', name: 'Búfalo'},
  {number: '83', name: 'Búho'},
  {number: '84', name: 'Pavo Real Blanco'},
  {number: '85', name: 'Tucán Dorado'},
  {number: '86', name: 'Pantera Negra'},
  {number: '87', name: 'Águila Real'},
  {number: '88', name: 'Tigre Blanco'},
  {number: '89', name: 'Anguila'},
  {number: '90', name: 'Cobra'},
  {number: '91', name: 'Puma Dorado'},
  {number: '92', name: 'Delfín Rosado'},
  {number: '93', name: 'Ballena Azul'},
  {number: '94', name: 'Alacrán Rojo'},
  {number: '95', name: 'Caimán Verde'},
  {number: '96', name: 'Venado Real'},
  {number: '97', name: 'Loro'},
  {number: '98', name: 'Tiburón Blanco'},
  {number: '99', name: 'Centena Dorada'},
];

export const GUACHARITO_101_ANIMALITOS: AnimalitoEntry[] = [
  ...CENTENA_100_ANIMALITOS.filter(a => a.number !== '99'),
  {number: '99', name: 'Comodín (Centena Dorada)', multiplier: 150},
];

export const SELVA_PLUS_103_ANIMALITOS: AnimalitoEntry[] = [
  ...STANDARD_38_ANIMALITOS,
  {number: '37', name: 'Tortuga'},
  {number: '38', name: 'Búfalo'},
  {number: '39', name: 'Lechuza'},
  {number: '40', name: 'Avispa'},
  {number: '41', name: 'Canguro'},
  {number: '42', name: 'Tucán'},
  {number: '43', name: 'Mariposa'},
  {number: '44', name: 'Chigüire'},
  {number: '45', name: 'Garza'},
  {number: '46', name: 'Puma'},
  {number: '47', name: 'Pavo Real'},
  {number: '48', name: 'Puercoespín'},
  {number: '49', name: 'Pereza'},
  {number: '50', name: 'Canario'},
  {number: '51', name: 'Pelícano'},
  {number: '52', name: 'Pulpo'},
  {number: '53', name: 'Caracol'},
  {number: '54', name: 'Grillo'},
  {number: '55', name: 'Oso Hormiguero'},
  {number: '56', name: 'Tiburón'},
  {number: '57', name: 'Pato'},
  {number: '58', name: 'Hormiga'},
  {number: '59', name: 'Pantera'},
  {number: '60', name: 'Camaleón'},
  {number: '61', name: 'Panda'},
  {number: '62', name: 'Cachicamo'},
  {number: '63', name: 'Cangrejo'},
  {number: '64', name: 'Gavilán'},
  {number: '65', name: 'Araña'},
  {number: '66', name: 'Lobo'},
  {number: '67', name: 'Avestruz'},
  {number: '68', name: 'Jaguar'},
  {number: '69', name: 'Conejo'},
  {number: '70', name: 'Bisonte'},
  {number: '71', name: 'Guacamaya'},
  {number: '72', name: 'Gorila'},
  {number: '73', name: 'Hipopótamo'},
  {number: '74', name: 'Turpial'},
  {number: '75', name: 'Guácharo'},
  {number: '76', name: 'Rinoceronte'},
  {number: '77', name: 'Pingüino'},
  {number: '78', name: 'Antílope'},
  {number: '79', name: 'Calamar'},
  {number: '80', name: 'Murciélago'},
  {number: '81', name: 'Cuervo'},
  {number: '82', name: 'Cucaracha'},
  {number: '83', name: 'Búho'},
  {number: '84', name: 'Camarón'},
  {number: '85', name: 'Hamster'},
  {number: '86', name: 'Buey'},
  {number: '87', name: 'Cabra'},
  {number: '88', name: 'Erizo de mar'},
  {number: '89', name: 'Anguila'},
  {number: '90', name: 'Hurón'},
  {number: '91', name: 'Morrocoy'},
  {number: '92', name: 'Cisne'},
  {number: '93', name: 'Gaviota'},
  {number: '94', name: 'Paují'},
  {number: '95', name: 'Escarabajo'},
  {number: '96', name: 'Caballito de mar'},
  {number: '97', name: 'Loro'},
  {number: '98', name: 'Cocodrilo'},
  {number: '99', name: 'Halcón'},
  {number: 'A', name: 'Comodín A (Leoncito)', multiplier: 150},
  {number: 'B', name: 'Comodín B (Selva Plus)', multiplier: 200},
];

export const LOTO_CHAIMA_57_ANIMALITOS: AnimalitoEntry[] = [
  ...STANDARD_38_ANIMALITOS,
  {number: '37', name: 'Tortuga'},
  {number: '38', name: 'Búfalo'},
  {number: '39', name: 'Lechuza'},
  {number: '40', name: 'Avispa'},
  {number: '41', name: 'Canguro'},
  {number: '42', name: 'Tucán'},
  {number: '43', name: 'Mariposa'},
  {number: '44', name: 'Chigüire'},
  {number: '45', name: 'Garza'},
  {number: '46', name: 'Puma'},
  {number: '47', name: 'Pavo Real'},
  {number: '48', name: 'Puercoespín'},
  {number: '49', name: 'Pereza'},
  {number: '50', name: 'Canario'},
  {number: '51', name: 'Pelícano'},
  {number: '52', name: 'Pulpo'},
  {number: '53', name: 'Caracol'},
  {number: '54', name: 'Grillo'},
  {number: '55', name: 'Oso Hormiguero'},
  {number: '56', name: 'Tiburón'},
  {number: '57', name: 'Pato'},
];

export const DEFAULT_DRAW_HOURS_ON_HOUR = [
  '08:00',
  '09:00',
  '10:00',
  '11:00',
  '12:00',
  '13:00',
  '14:00',
  '15:00',
  '16:00',
  '17:00',
  '18:00',
  '19:00',
];

export const DEFAULT_DRAW_HOURS_HALF_HOUR = [
  '09:30',
  '10:30',
  '11:30',
  '12:30',
  '13:30',
  '14:30',
  '15:30',
  '16:30',
  '17:30',
  '18:30',
  '19:30',
];

export interface DefaultProductSeed {
  code: string;
  name: string;
  payout_multiplier: number;
  animal_set: AnimalSet;
  draw_times: string[];
}

export const DEFAULT_LOTTERY_PRODUCTS: DefaultProductSeed[] = [
  {
    code: 'GA',
    name: 'Guácharo Activo',
    payout_multiplier: 60,
    animal_set: 'extended_77',
    draw_times: DEFAULT_DRAW_HOURS_ON_HOUR,
  },
  {
    code: 'LA',
    name: 'Lotto Activo',
    payout_multiplier: 30,
    animal_set: 'standard_38',
    draw_times: DEFAULT_DRAW_HOURS_ON_HOUR,
  },
  {
    code: 'GR',
    name: 'La Granjita',
    payout_multiplier: 30,
    animal_set: 'standard_38',
    draw_times: DEFAULT_DRAW_HOURS_ON_HOUR,
  },
  {
    code: 'SP',
    name: 'Selva Plus',
    payout_multiplier: 80,
    animal_set: 'selva_103',
    draw_times: [
      '08:15',
      '09:15',
      '10:15',
      '11:15',
      '12:15',
      '13:15',
      '14:15',
      '15:15',
      '16:15',
      '17:15',
      '18:15',
      '19:15',
      '20:15',
    ],
  },
  {
    code: 'LC',
    name: 'Loto Chaima',
    payout_multiplier: 40,
    animal_set: 'loto_chaima_57',
    draw_times: [
      '08:00',
      '09:00',
      '10:00',
      '11:00',
      '12:00',
      '13:00',
      '14:00',
      '15:00',
      '16:00',
      '17:00',
      '18:00',
      '19:00',
    ],
  },
  {
    code: 'GU',
    name: 'El Guacharito Millonario',
    payout_multiplier: 70,
    animal_set: 'guacharito_101',
    draw_times: [
      '08:30', '09:30', '10:30', '11:30', '12:30', '13:30',
      '14:30', '15:30', '16:30', '17:30', '18:30', '19:30'
    ],
  },
];

export const DEFAULT_TRIPLE_PRODUCTS: DefaultProductSeed[] = [
  {
    code: 'TA',
    name: 'Trío Activo',
    payout_multiplier: 600,
    animal_set: 'triple_1000',
    draw_times: DEFAULT_DRAW_HOURS_ON_HOUR,
  },
  {
    code: 'TF',
    name: 'Triple Fácil',
    payout_multiplier: 600,
    animal_set: 'triple_1000',
    draw_times: ['13:00', '16:00', '19:00'],
  },
  {
    code: 'TZ',
    name: 'Triple Zulia',
    payout_multiplier: 600,
    animal_set: 'triple_1000',
    draw_times: ['12:45', '16:45', '19:05'],
  },
  {
    code: 'TC',
    name: 'Triple Chance',
    payout_multiplier: 600,
    animal_set: 'triple_1000',
    draw_times: ['13:00', '16:30', '19:00'],
  },
  {
    code: 'TZM',
    name: 'Triple Zamora',
    payout_multiplier: 600,
    animal_set: 'triple_1000',
    draw_times: ['12:00', '16:00', '19:00'],
  },
];

export function isTripleProduct(
  product: Pick<LotteryProduct, 'animal_set' | 'game_type_code' | 'formato_numero'>
): boolean {
  return (
    product.animal_set === 'triple_1000' ||
    product.game_type_code === 'TRIPLES' ||
    product.formato_numero === 'triple_3d'
  );
}

export function isTerminalProduct(
  product: Pick<LotteryProduct, 'animal_set' | 'game_type_code' | 'formato_numero'>
): boolean {
  return (
    product.animal_set === 'terminal_100' ||
    product.game_type_code === 'TERMINALES' ||
    product.formato_numero === 'dos_digitos'
  );
}

export function getRequiredSelections(
  product?: Pick<LotteryProduct, 'selecciones_por_jugada' | 'game_type_code'> | null
): number {
  if (!product) return 1;
  if (typeof product.selecciones_por_jugada === 'number' && product.selecciones_por_jugada > 0) {
    return product.selecciones_por_jugada;
  }
  return product.game_type_code === 'TRIPLETAS' ? 3 : 1;
}

export function isTripletaProduct(
  product?: Pick<
    LotteryProduct,
    'selecciones_por_jugada' | 'game_type_code' | 'modo_evaluacion'
  > | null
): boolean {
  if (!product) return false;
  return (
    getRequiredSelections(product) > 1 ||
    product.game_type_code === 'TRIPLETAS' ||
    product.modo_evaluacion === 'conjunto_sorteos_dia'
  );
}

export function getProductGameTypeCode(
  product: Pick<LotteryProduct, 'animal_set' | 'game_type_code' | 'formato_numero' | 'selecciones_por_jugada' | 'modo_evaluacion'>
): string {
  if (product.game_type_code) return product.game_type_code;
  if (isTripletaProduct(product)) return 'TRIPLETAS';
  if (isTripleProduct(product)) return 'TRIPLES';
  if (isTerminalProduct(product)) return 'TERMINALES';
  return 'ANIMALITOS';
}

export function getProductGameTypeLabel(
  product: Pick<LotteryProduct, 'animal_set' | 'game_type_code' | 'game_type_name' | 'formato_numero' | 'selecciones_por_jugada' | 'modo_evaluacion'>
): string {
  if (product.game_type_name) return product.game_type_name;
  if (isTripletaProduct(product)) return 'Tripletas';
  if (isTripleProduct(product)) return 'Triples';
  if (isTerminalProduct(product)) return 'Terminales';
  return 'Animalitos';
}

export function formatDrawTime12h(time24: string): string {
  const parts = time24.split(':');
  if (parts.length !== 2) return time24;
  const h = Number(parts[0]);
  const m = parts[1];
  if (Number.isNaN(h)) return time24;
  const suffix = h >= 12 ? 'PM' : 'AM';
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${m} ${suffix}`;
}

export function normalizeAnimalNumber(raw: string): string {
  const trimmed = raw.trim();
  const upper = trimmed
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toUpperCase()
    .replace(/\s+/g, ' ');
  if (upper === 'A' || upper === '0A' || upper === 'COMODIN A' || upper === 'LEONCITO') {
    return 'A';
  }
  if (upper === 'B' || upper === '0B' || upper === 'COMODIN B' || upper === 'SELVA PLUS') {
    return 'B';
  }
  if (trimmed === '0' || trimmed === '00') return trimmed;
  if (!/^\d+$/.test(trimmed)) return upper;
  const parsed = Number.parseInt(trimmed, 10);
  if (Number.isNaN(parsed) || parsed < 0) return trimmed;
  if (parsed === 0) return '0';
  return parsed < 10 ? `0${parsed}` : String(parsed);
}

export function normalizeTripleNumber(raw: string): string {
  const trimmed = raw.trim();
  if (!/^\d{1,3}$/.test(trimmed)) return trimmed;
  const parsed = Number.parseInt(trimmed, 10);
  if (Number.isNaN(parsed) || parsed < 0 || parsed > 999) return trimmed;
  return String(parsed).padStart(3, '0');
}

export function normalizeTerminalNumber(raw: string): string {
  const trimmed = raw.trim();
  if (!/^\d{1,2}$/.test(trimmed)) return trimmed;
  const parsed = Number.parseInt(trimmed, 10);
  if (Number.isNaN(parsed) || parsed < 0 || parsed > 99) return trimmed;
  return String(parsed).padStart(2, '0');
}

export function normalizeTokenByFormat(
  raw: string,
  formato?: GameNumberFormat,
  animalSet?: AnimalSet
): string {
  if (formato === 'triple_3d' || animalSet === 'triple_1000') {
    return normalizeTripleNumber(raw);
  }
  if (formato === 'dos_digitos' || animalSet === 'terminal_100') {
    return normalizeTerminalNumber(raw);
  }
  if (formato === 'libre') {
    return raw.trim();
  }
  return normalizeAnimalNumber(raw);
}

export function normalizePlayNumber(raw: string, animalSet?: AnimalSet): string {
  if (animalSet === 'triple_1000') return normalizeTripleNumber(raw);
  if (animalSet === 'terminal_100') return normalizeTerminalNumber(raw);
  return normalizeAnimalNumber(raw);
}

export function sortCombinationTokens(tokens: string[]): string[] {
  return [...tokens].sort((a, b) => {
    if (a === b) return 0;
    if (a === '0') return -1;
    if (b === '0') return 1;
    if (a === '00') return -1;
    if (b === '00') return 1;
    const na = /^\d+$/.test(a) ? Number.parseInt(a, 10) : Number.POSITIVE_INFINITY;
    const nb = /^\d+$/.test(b) ? Number.parseInt(b, 10) : Number.POSITIVE_INFINITY;
    if (na !== nb) return na - nb;
    return a.localeCompare(b);
  });
}

export function formatPlayCombination(tokens: string[]): string {
  return tokens.join('-');
}

export function getLocalTodayISO(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export const TRIPLETA_DRAW_WINDOW = 11;

export interface TripletaWindowInfo {
  totalDraws: number;
  startDate: string;
  startTime: string;
  endDate: string;
  endTime: string;
  crossesNextDay: boolean;
  extraDays: number;
  summaryText: string;
}

function addDaysISO(dateIso: string, days: number): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(dateIso);
  if (!match) return dateIso;
  const d = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]) + days);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function getTripletaDrawWindow(
  drawTimes: string[] | undefined | null,
  startDateIso: string,
  startTime: string,
  count = TRIPLETA_DRAW_WINDOW
): TripletaWindowInfo | null {
  const times = Array.from(
    new Set((drawTimes ?? []).map((t) => t.trim()).filter(Boolean))
  ).sort((a, b) => a.localeCompare(b));
  if (times.length === 0 || !startTime) return null;

  const limit = Math.max(1, count);
  let startIdx = times.findIndex((t) => t >= startTime);
  let startDayOffset = 0;
  if (startIdx < 0) {
    startIdx = 0;
    startDayOffset = 1;
  }

  const endAbs = startIdx + limit - 1;
  const endDayOffset = startDayOffset + Math.floor(endAbs / times.length);
  const endTime = times[endAbs % times.length];
  const actualStartDate = startDayOffset > 0 ? addDaysISO(startDateIso, startDayOffset) : startDateIso;
  const endDate = endDayOffset > 0 ? addDaysISO(startDateIso, endDayOffset) : startDateIso;
  const extraDays = endDayOffset - startDayOffset;
  const crossesNextDay = extraDays > 0;

  const startLabel = formatDrawTime12h(times[startIdx]);
  const endLabel = formatDrawTime12h(endTime);
  const endDateShort = endDate.slice(5).split('-').reverse().join('/');
  const summaryText = crossesNextDay
    ? `${limit} sorteos (${startLabel} → ${endLabel} del ${endDateShort})`
    : `${limit} sorteos (${startLabel} → ${endLabel})`;

  return {
    totalDraws: limit,
    startDate: actualStartDate,
    startTime: times[startIdx],
    endDate,
    endTime,
    crossesNextDay,
    extraDays,
    summaryText,
  };
}

export function formatMoney(amount: number, currency = 'Bs.'): string {
  const safe = Number.isFinite(amount) ? amount : 0;
  return `${currency} ${safe.toLocaleString('es-VE', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;
}

export const ROULETTE_RED_NUMBERS = new Set<number>([
  1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36,
]);

export type RouletteColor = 'green' | 'red' | 'black';

export function getRouletteColor(animalNumber: string): RouletteColor {
  const trimmed = animalNumber.trim();
  if (trimmed === '0' || trimmed === '00') return 'green';
  const num = Number.parseInt(trimmed, 10);
  if (Number.isNaN(num) || num <= 0) return 'green';
  if (num > 36) return num % 2 === 0 ? 'black' : 'red';
  return ROULETTE_RED_NUMBERS.has(num) ? 'red' : 'black';
}

export function getShortAnimalName(name: string): string {
  if (!name) return '';
  return name
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim()
    .slice(0, 3)
    .toUpperCase();
}

