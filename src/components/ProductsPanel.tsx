import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {Download, Image as ImageIcon, Layers, PackageCheck, Pencil, Plus, Power, Settings2, Trash2, Upload, X} from 'lucide-react';
import {api, SchemaNotMigratedError} from '../lib/api';
import {
  CENTENA_100_ANIMALITOS,
  DEFAULT_DRAW_HOURS_ON_HOUR,
  DEFAULT_SYSTEM_GAME_TYPES,
  EXTENDED_77_ANIMALITOS,
  LOTO_CHAIMA_57_ANIMALITOS,
  MEGA_40_ANIMALITOS,
  SELVA_PLUS_103_ANIMALITOS,
  STANDARD_38_ANIMALITOS,
  formatDrawTime12h,
  getProductGameTypeCode,
  getProductGameTypeLabel,
  getRequiredSelections,
  isTerminalProduct,
  isTripleProduct,
  isTripletaProduct,
  type AnimalSet,
  type AnimalitoEntry,
  type GameEvaluationMode,
  type GameNumberFormat,
  type GameTypeDefinition,
  type LotteryProduct,
  type Role,
} from '../shared/animalitos';
import {BancaProductosModule} from './BancaProductosModule';

async function imageSourceToCompactDataUrl(src: string, label: string, size = 72): Promise<string> {
  const img = await new Promise<HTMLImageElement>((resolve, reject) => {
    const el = new Image();
    el.onload = () => resolve(el);
    el.onerror = () => reject(new Error(`No se pudo leer la imagen ${label}`));
    el.src = src;
  });
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) {
    throw new Error('Tu navegador no soporta conversión de imagen en canvas.');
  }
  ctx.clearRect(0, 0, size, size);
  const scale = Math.min(size / img.naturalWidth, size / img.naturalHeight);
  const drawW = img.naturalWidth * scale;
  const drawH = img.naturalHeight * scale;
  const dx = (size - drawW) / 2;
  const dy = (size - drawH) / 2;
  ctx.drawImage(img, dx, dy, drawW, drawH);
  const webp = canvas.toDataURL('image/webp', 0.74);
  if (webp.startsWith('data:image/webp')) {
    return webp;
  }
  return canvas.toDataURL('image/jpeg', 0.78);
}

async function fileToCompactImageDataUrl(file: File, size = 72): Promise<string> {
  const objectUrl = URL.createObjectURL(file);
  try {
    return await imageSourceToCompactDataUrl(objectUrl, file.name, size);
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

async function compactOversizedDataUrl(url: string): Promise<string> {
  if (!url.startsWith('data:image/') || url.length <= 6000) {
    return url;
  }
  try {
    const compacted = await imageSourceToCompactDataUrl(url, 'imagen existente', 72);
    return compacted.length < url.length ? compacted : url;
  } catch {
    return url;
  }
}

function matchAnimalIndexFromFilename(filename: string, list: AnimalitoEntry[]): number {
  const base = filename.replace(/\.[^.]+$/, '').trim();
  const leadingMatch = /^([0-9]{1,3}|[A-Za-z])(?:[^0-9A-Za-z]|$)/.exec(base);
  const token = (leadingMatch ? leadingMatch[1] : base).trim().toUpperCase();
  const exactIdx = list.findIndex((a) => a.number.trim().toUpperCase() === token);
  if (exactIdx >= 0) return exactIdx;
  if (/^\d+$/.test(token) && token !== '0' && token !== '00') {
    const padded = token.length === 1 ? `0${token}` : token;
    const padIdx = list.findIndex((a) => a.number.trim().toUpperCase() === padded);
    if (padIdx >= 0) return padIdx;
    const stripped = String(Number.parseInt(token, 10));
    return list.findIndex((a) => a.number.trim() === stripped);
  }
  return -1;
}

interface ProductsPanelProps {
  products: LotteryProduct[];
  userRole: Role;
  currentUserId?: number;
  canManageOverride?: boolean;
  onRefresh: () => Promise<void>;
}

const TRIPLE_HOURS_3 = '13:00, 16:00, 19:00';
const TRIPLE_HOURS_ZULIA = '12:45, 16:45, 19:05';
const HOURS_ON_THE_HOUR = DEFAULT_DRAW_HOURS_ON_HOUR.join(', ');

const EVAL_MODE_LABELS: Record<GameEvaluationMode, string> = {
  exacto: 'Acierto exacto por sorteo',
  terminal_2d: 'Últimos 2 dígitos (Terminal)',
  conjunto_sorteos_dia: 'Multi-sorteo · 11 sorteos consecutivos (Tripleta)',
};

const FORMAT_LABELS: Record<GameNumberFormat, string> = {
  animalito_2d: 'Animalitos (0, 00, 01–99 y Comodines)',
  triple_3d: 'Triples (000–999)',
  dos_digitos: 'Dos dígitos (00–99)',
  libre: 'Texto / libre',
};

export const ProductsPanel: React.FC<ProductsPanelProps> = ({
  products,
  userRole,
  currentUserId,
  canManageOverride = true,
  onRefresh,
}) => {
  const canManage =
    userRole === 'ROLE_MASTER_ADMIN' &&
    canManageOverride;

  const [gameTypes, setGameTypes] = useState<GameTypeDefinition[]>(DEFAULT_SYSTEM_GAME_TYPES);
  const [migrationNeeded, setMigrationNeeded] = useState(false);
  const [categoryFilter, setCategoryFilter] = useState<string>('all');
  const [showBancaProductsModal, setShowBancaProductsModal] = useState(false);

  // Create Product Modal
  const [showModal, setShowModal] = useState(false);
  const [selectedGameTypeId, setSelectedGameTypeId] = useState<number>(
    DEFAULT_SYSTEM_GAME_TYPES[0].id
  );
  const [name, setName] = useState('');
  const [code, setCode] = useState('');
  const [multiplier, setMultiplier] = useState('30');
  const [animalSet, setAnimalSet] = useState<AnimalSet>('standard_38');
  const [seleccionesPorJugada, setSeleccionesPorJugada] = useState('1');
  const [comisionBasePct, setComisionBasePct] = useState('15');
  const [cupoBaseMax, setCupoBaseMax] = useState('5000');
  const [productoReferenciaId, setProductoReferenciaId] = useState<string>('');
  const [customAnimalsText, setCustomAnimalsText] = useState(
    '0:Delfín\n00:Ballena\n01:Carnero\n02:Toro\n03:Ciempiés'
  );
  const [drawTimesText, setDrawTimesText] = useState(HOURS_ON_THE_HOUR);
  const [minBet, setMinBet] = useState('1');
  const [maxBet, setMaxBet] = useState('5000');
  const [currency, setCurrency] = useState('Bs.');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Edit existing product modal
  const [editingProduct, setEditingProduct] = useState<LotteryProduct | null>(null);
  const [editName, setEditName] = useState('');
  const [editMult, setEditMult] = useState('');
  const [editMinBet, setEditMinBet] = useState('');
  const [editMaxBet, setEditMaxBet] = useState('');
  const [editDrawTimes, setEditDrawTimes] = useState('');
  const [editGameTypeId, setEditGameTypeId] = useState<string>('');
  const [editSelecciones, setEditSelecciones] = useState('1');
  const [editComisionBase, setEditComisionBase] = useState('15');
  const [editCupoBase, setEditCupoBase] = useState('5000');
  const [editRefProdId, setEditRefProdId] = useState<string>('');
  const [editError, setEditError] = useState<string | null>(null);
  const [editSaving, setEditSaving] = useState(false);

  // Per-Product Figures & Images Modal
  const [animalsModalProduct, setAnimalsModalProduct] = useState<LotteryProduct | null>(null);
  const [draftAnimals, setDraftAnimals] = useState<AnimalitoEntry[]>([]);
  const [newFigNum, setNewFigNum] = useState('');
  const [newFigName, setNewFigName] = useState('');
  const [newFigMult, setNewFigMult] = useState('');
  const [animalsSearch, setAnimalsSearch] = useState('');
  const [animalsLoading, setAnimalsLoading] = useState(false);
  const [animalsSaving, setAnimalsSaving] = useState(false);
  const [animalsError, setAnimalsError] = useState<string | null>(null);
  const [animalsSuccess, setAnimalsSuccess] = useState<string | null>(null);
  const [animalsSqlNeeded, setAnimalsSqlNeeded] = useState(false);
  const animalsModalIdRef = useRef<number | null>(null);

  // Dynamic Game Types Modal
  const [showGameTypesModal, setShowGameTypesModal] = useState(false);
  const [editingGtId, setEditingGtId] = useState<number | null>(null);
  const [gtCode, setGtCode] = useState('');
  const [gtName, setGtName] = useState('');
  const [gtDesc, setGtDesc] = useState('');
  const [gtSelections, setGtSelections] = useState('1');
  const [gtMult, setGtMult] = useState('30');
  const [gtComision, setGtComision] = useState('15');
  const [gtCupo, setGtCupo] = useState('5000');
  const [gtFormato, setGtFormato] = useState<GameNumberFormat>('animalito_2d');
  const [gtConjunto, setGtConjunto] = useState('standard_38');
  const [gtEvalMode, setGtEvalMode] = useState<GameEvaluationMode>('exacto');
  const [gtOrdenImporta, setGtOrdenImporta] = useState(false);
  const [gtPermiteRepetidos, setGtPermiteRepetidos] = useState(false);
  const [gtActivo, setGtActivo] = useState(true);
  const [gtSaving, setGtSaving] = useState(false);
  const [gtError, setGtError] = useState<string | null>(null);
  const [gtSuccess, setGtSuccess] = useState<string | null>(null);

  const loadGameTypes = useCallback(async () => {
    try {
      const res = await api.getGameTypes();
      if (Array.isArray(res.game_types) && res.game_types.length > 0) {
        setGameTypes(res.game_types);
        setMigrationNeeded(false);
      }
    } catch (err) {
      if (err instanceof SchemaNotMigratedError) {
        setMigrationNeeded(true);
      }
    }
  }, []);

  useEffect(() => {
    loadGameTypes();
  }, [loadGameTypes]);

  const activeGameTypes = useMemo(
    () => gameTypes.filter((gt) => gt.activo),
    [gameTypes]
  );

  const selectedCreateGt = useMemo(
    () =>
      gameTypes.find((g) => g.id === selectedGameTypeId) ??
      activeGameTypes[0] ??
      DEFAULT_SYSTEM_GAME_TYPES[0],
    [gameTypes, activeGameTypes, selectedGameTypeId]
  );

  const referenceLotteryCandidates = useMemo(
    () => products.filter((p) => !isTripletaProduct(p)),
    [products]
  );

  const tripletaCount = useMemo(
    () => products.filter((p) => isTripletaProduct(p)).length,
    [products]
  );

  const categoryCounts = useMemo(() => {
    const map = new Map<string, number>();
    for (const p of products) {
      const c = getProductGameTypeCode(p);
      map.set(c, (map.get(c) ?? 0) + 1);
    }
    return map;
  }, [products]);

  const visibleProducts = useMemo(() => {
    if (categoryFilter === 'all') return products;
    return products.filter((p) => getProductGameTypeCode(p) === categoryFilter);
  }, [products, categoryFilter]);

  const applyGameTypeDefaults = (gt: GameTypeDefinition) => {
    setSelectedGameTypeId(gt.id);
    setMultiplier(String(gt.multiplicador_defecto));
    setSeleccionesPorJugada(String(gt.selecciones_por_jugada));
    setComisionBasePct(String(gt.comision_base_pct));
    setCupoBaseMax(String(gt.cupo_base_max));
    setMaxBet(String(gt.cupo_base_max));
    setAnimalSet(gt.conjunto_elementos || 'standard_38');
    if (gt.formato_numero === 'triple_3d') {
      setDrawTimesText(TRIPLE_HOURS_3);
    } else {
      setDrawTimesText(HOURS_ON_THE_HOUR);
    }
    if (gt.modo_evaluacion === 'conjunto_sorteos_dia' && referenceLotteryCandidates[0]) {
      setProductoReferenciaId(String(referenceLotteryCandidates[0].id));
    } else {
      setProductoReferenciaId('');
    }
  };

  const openCreateModal = (presetCode?: string) => {
    const targetGt =
      (presetCode && gameTypes.find((g) => g.code === presetCode)) ||
      activeGameTypes[0] ||
      DEFAULT_SYSTEM_GAME_TYPES[0];
    setName('');
    setCode('');
    setMinBet('1');
    setCurrency('Bs.');
    setError(null);
    applyGameTypeDefaults(targetGt);
    setShowModal(true);
  };

  const handleSelectReferenceLottery = (refIdStr: string) => {
    setProductoReferenciaId(refIdStr);
    const ref = products.find((p) => String(p.id) === refIdStr);
    if (ref) {
      if (ref.draw_times.length > 0) {
        setDrawTimesText(ref.draw_times.join(', '));
      }
      if (ref.animal_set && ref.animal_set !== 'custom') {
        setAnimalSet(ref.animal_set);
      }
    }
  };

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);

    const drawTimes = drawTimesText
      .split(/[\s,;]+/)
      .map((t) => t.trim())
      .filter((t) => /^\d{2}:\d{2}$/.test(t));

    if (drawTimes.length === 0) {
      setError('Ingresa al menos un horario válido en formato 24h (ejemplo: 13:00, 16:00, 19:00).');
      return;
    }

    let customAnimals: AnimalitoEntry[] | undefined;
    if (animalSet === 'custom') {
      customAnimals = customAnimalsText
        .split('\n')
        .map((line) => line.trim())
        .filter(Boolean)
        .map((line) => {
          const [num, ...rest] = line.split(/[:\-|,]/);
          return {number: (num || '').trim(), name: rest.join(' ').trim()};
        })
        .filter((a) => a.number && a.name);
      if (customAnimals.length === 0) {
        setError('Agrega al menos un elemento en formato "01:Carnero" (uno por línea).');
        return;
      }
    }

    setSubmitting(true);
    try {
      await api.createProduct({
        name,
        code,
        payout_multiplier: Number(multiplier),
        animal_set: animalSet,
        animals: customAnimals,
        draw_times: drawTimes,
        close_minutes_before: 5,
        min_bet: Number(minBet),
        max_bet: Number(maxBet),
        currency,
        tipo_juego_id: selectedCreateGt?.id ?? null,
        selecciones_por_jugada: Number(seleccionesPorJugada) || 1,
        comision_base_pct: Number(comisionBasePct) || 15,
        cupo_base_max: Number(cupoBaseMax) || Number(maxBet) || 5000,
        producto_referencia_id: productoReferenciaId ? Number(productoReferenciaId) : null,
      });
      setShowModal(false);
      setName('');
      setCode('');
      await onRefresh();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'No se pudo agregar el producto.');
    } finally {
      setSubmitting(false);
    }
  };

  const handleToggleActive = async (product: LotteryProduct) => {
    await api.updateProduct(product.id, {active: product.active !== 1});
    await onRefresh();
  };

  const openEditModal = (product: LotteryProduct) => {
    setEditingProduct(product);
    setEditName(product.name);
    setEditMult(String(product.payout_multiplier));
    setEditMinBet(String(product.min_bet));
    setEditMaxBet(String(product.max_bet));
    setEditDrawTimes(product.draw_times.join(', '));
    const matchedGt =
      gameTypes.find((g) => g.id === product.tipo_juego_id) ||
      gameTypes.find((g) => g.code === getProductGameTypeCode(product));
    setEditGameTypeId(matchedGt ? String(matchedGt.id) : '');
    setEditSelecciones(String(getRequiredSelections(product)));
    setEditComisionBase(String(product.comision_base_pct ?? 15));
    setEditCupoBase(String(product.cupo_base_max ?? product.max_bet ?? 5000));
    setEditRefProdId(product.producto_referencia_id ? String(product.producto_referencia_id) : '');
    setEditError(null);
  };

  const handleSaveEdit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingProduct) return;
    setEditError(null);

    const drawTimes = editDrawTimes
      .split(/[\s,;]+/)
      .map((t) => t.trim())
      .filter((t) => /^\d{2}:\d{2}$/.test(t));

    if (drawTimes.length === 0) {
      setEditError('Ingresa al menos un horario válido en formato 24h (ejemplo: 12:45, 16:45, 19:05).');
      return;
    }

    const multVal = Number(editMult);
    const minVal = Number(editMinBet);
    const maxVal = Number(editMaxBet);
    if (!Number.isFinite(multVal) || multVal < 1) {
      setEditError('El multiplicador debe ser mayor o igual a 1.');
      return;
    }
    if (!Number.isFinite(minVal) || minVal <= 0 || !Number.isFinite(maxVal) || maxVal < minVal) {
      setEditError('Verifica los límites mínimo y máximo de apuesta.');
      return;
    }

    setEditSaving(true);
    try {
      await api.updateProduct(editingProduct.id, {
        name: editName.trim(),
        payout_multiplier: multVal,
        min_bet: minVal,
        max_bet: maxVal,
        draw_times: drawTimes,
        tipo_juego_id: editGameTypeId ? Number(editGameTypeId) : null,
        selecciones_por_jugada: Number(editSelecciones) || 1,
        comision_base_pct: Number(editComisionBase) || 15,
        cupo_base_max: Number(editCupoBase) || maxVal,
        producto_referencia_id: editRefProdId ? Number(editRefProdId) : null,
      });
      setEditingProduct(null);
      await onRefresh();
    } catch (err) {
      setEditError(err instanceof Error ? err.message : 'No se pudieron guardar los cambios.');
    } finally {
      setEditSaving(false);
    }
  };

  const openAnimalsModal = (product: LotteryProduct) => {
    const source =
      product.animals && product.animals.length > 0
        ? product.animals
        : STANDARD_38_ANIMALITOS;
    animalsModalIdRef.current = product.id;
    setAnimalsModalProduct(product);
    setDraftAnimals(
      source.map((a) => ({
        number: a.number,
        name: a.name,
        multiplier: a.multiplier,
        image_url: a.image_url ?? null,
      }))
    );
    setNewFigNum('');
    setNewFigName('');
    setNewFigMult('');
    setAnimalsSearch('');
    setAnimalsError(null);
    setAnimalsSuccess(null);
    setAnimalsSqlNeeded(false);

    const needsHydration = product.animals?.some((a) => a.has_image && !a.image_url);
    if (needsHydration) {
      setAnimalsLoading(true);
      void api
        .getProductAnimals(product.id)
        .then((res) => {
          if (animalsModalIdRef.current !== product.id || !res || !Array.isArray(res.animals)) {
            return;
          }
          setDraftAnimals(
            res.animals.map((a) => ({
              number: a.number,
              name: a.name,
              multiplier: a.multiplier,
              image_url: a.image_url ?? null,
            }))
          );
        })
        .catch((err) => {
          if (animalsModalIdRef.current === product.id) {
            setAnimalsError(
              err instanceof Error ? err.message : 'No se pudieron cargar las imágenes existentes.'
            );
          }
        })
        .finally(() => {
          if (animalsModalIdRef.current === product.id) {
            setAnimalsLoading(false);
          }
        });
    } else {
      setAnimalsLoading(false);
    }
  };

  const applyPresetToDraftAnimals = (presetList: AnimalitoEntry[]) => {
    const existingImgMap = new Map<string, string>();
    for (const a of draftAnimals) {
      if (a.image_url) existingImgMap.set(a.number.trim().toUpperCase(), a.image_url);
    }
    setDraftAnimals(
      presetList.map((a) => ({
        number: a.number,
        name: a.name,
        multiplier: a.multiplier,
        image_url: existingImgMap.get(a.number.trim().toUpperCase()) ?? null,
      }))
    );
    setAnimalsSuccess(`Plantilla aplicada (${presetList.length} figuras). Guarda los cambios para confirmar.`);
  };

  const handleAddDraftAnimal = () => {
    const num = newFigNum.trim();
    const nm = newFigName.trim() || num;
    if (!num) {
      setAnimalsError('Ingresa el número o código de la figura (ej. 01, 37, A).');
      return;
    }
    if (draftAnimals.some((a) => a.number.trim().toUpperCase() === num.toUpperCase())) {
      setAnimalsError(`Ya existe una figura con el número "${num}".`);
      return;
    }
    const multNum = Number(newFigMult);
    setDraftAnimals((prev) => [
      ...prev,
      {
        number: num,
        name: nm,
        multiplier: Number.isFinite(multNum) && multNum > 0 ? multNum : undefined,
        image_url: null,
      },
    ]);
    setNewFigNum('');
    setNewFigName('');
    setNewFigMult('');
    setAnimalsError(null);
  };

  const handleBulkUploadAnimalImages = async (files: FileList | null) => {
    if (!files || files.length === 0) return;
    setAnimalsError(null);
    setAnimalsSuccess(null);
    const updated = draftAnimals.map((a) => ({...a}));
    let matchedCount = 0;
    const unmatched: string[] = [];

    for (const file of Array.from(files)) {
      const idx = matchAnimalIndexFromFilename(file.name, updated);
      if (idx >= 0) {
        const dataUrl = await fileToCompactImageDataUrl(file, 72);
        updated[idx].image_url = dataUrl;
        matchedCount++;
      } else {
        unmatched.push(file.name);
      }
    }
    setDraftAnimals(updated);
    if (matchedCount > 0) {
      setAnimalsSuccess(
        `Se asignaron ${matchedCount} imágenes automáticamente${
          unmatched.length > 0 ? ` (${unmatched.length} sin coincidencia por número en el nombre)` : ''
        }. Haz clic en "Guardar Figuras e Imágenes" para aplicar.`
      );
    } else {
      setAnimalsError(
        'Ningún archivo coincidió por número. Nombra los archivos iniciando con el número (ej. 0.png, 00.png, 01.png o 01-carnero.png).'
      );
    }
  };

  const handleSingleUploadAnimalImage = async (index: number, file: File | undefined) => {
    if (!file) return;
    setAnimalsError(null);
    try {
      const dataUrl = await fileToCompactImageDataUrl(file, 72);
      setDraftAnimals((prev) =>
        prev.map((item, i) => (i === index ? {...item, image_url: dataUrl} : item))
      );
    } catch (err) {
      setAnimalsError(err instanceof Error ? err.message : 'No se pudo procesar la imagen.');
    }
  };

  const handleSaveAnimalsModal = async () => {
    if (!animalsModalProduct) return;
    const baseList = draftAnimals
      .map((a) => ({
        number: a.number.trim(),
        name: a.name.trim() || a.number.trim(),
        ...(typeof a.multiplier === 'number' && a.multiplier > 0 ? {multiplier: a.multiplier} : {}),
        ...(a.image_url && a.image_url.trim() ? {image_url: a.image_url.trim()} : {}),
      }))
      .filter((a) => a.number.length > 0);

    if (baseList.length === 0) {
      setAnimalsError('Debe quedar al menos 1 figura o número en el producto.');
      return;
    }

    setAnimalsSaving(true);
    setAnimalsError(null);
    setAnimalsSuccess(null);
    setAnimalsSqlNeeded(false);

    try {
      const cleaned: AnimalitoEntry[] = await Promise.all(
        baseList.map(async (item) =>
          item.image_url
            ? {...item, image_url: await compactOversizedDataUrl(item.image_url)}
            : item
        )
      );
      await api.updateProductAnimals(animalsModalProduct.id, {animals: cleaned});
      animalsModalIdRef.current = null;
      setAnimalsModalProduct(null);
      await onRefresh();
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'No se pudieron guardar las figuras.';
      if (err instanceof SchemaNotMigratedError || /mhplay_update_product_animals|404|PGRST202/i.test(msg)) {
        setAnimalsSqlNeeded(true);
        setAnimalsError(
          'Falta ejecutar la migración SQL 017 en Supabase para guardar figuras e imágenes por producto.'
        );
      } else {
        setAnimalsError(msg);
      }
    } finally {
      setAnimalsSaving(false);
    }
  };

  const resetGtForm = () => {
    setEditingGtId(null);
    setGtCode('');
    setGtName('');
    setGtDesc('');
    setGtSelections('1');
    setGtMult('30');
    setGtComision('15');
    setGtCupo('5000');
    setGtFormato('animalito_2d');
    setGtConjunto('standard_38');
    setGtEvalMode('exacto');
    setGtOrdenImporta(false);
    setGtPermiteRepetidos(false);
    setGtActivo(true);
    setGtError(null);
  };

  const startEditGt = (gt: GameTypeDefinition) => {
    setEditingGtId(gt.id);
    setGtCode(gt.code);
    setGtName(gt.name);
    setGtDesc(gt.description);
    setGtSelections(String(gt.selecciones_por_jugada));
    setGtMult(String(gt.multiplicador_defecto));
    setGtComision(String(gt.comision_base_pct));
    setGtCupo(String(gt.cupo_base_max));
    setGtFormato(gt.formato_numero);
    setGtConjunto(gt.conjunto_elementos);
    setGtEvalMode(gt.modo_evaluacion);
    setGtOrdenImporta(gt.orden_importa);
    setGtPermiteRepetidos(gt.permite_repetidos);
    setGtActivo(gt.activo);
    setGtError(null);
    setGtSuccess(null);
  };

  const handleSaveGameType = async (e: React.FormEvent) => {
    e.preventDefault();
    setGtError(null);
    setGtSuccess(null);
    setGtSaving(true);
    try {
      await api.upsertGameType({
        id: editingGtId,
        code: gtCode,
        name: gtName,
        description: gtDesc,
        selecciones_por_jugada: Number(gtSelections) || 1,
        orden_importa: gtOrdenImporta,
        permite_repetidos: gtPermiteRepetidos,
        formato_numero: gtFormato,
        conjunto_elementos: gtConjunto,
        modo_evaluacion: gtEvalMode,
        multiplicador_defecto: Number(gtMult) || 30,
        comision_base_pct: Number(gtComision) || 15,
        cupo_base_max: Number(gtCupo) || 5000,
        activo: gtActivo,
      });
      await loadGameTypes();
      await onRefresh();
      setGtSuccess(editingGtId ? 'Tipo de juego actualizado.' : 'Nuevo tipo de juego creado.');
      resetGtForm();
    } catch (err) {
      setGtError(err instanceof Error ? err.message : 'No se pudo guardar el tipo de juego.');
    } finally {
      setGtSaving(false);
    }
  };

  if (userRole === 'banca') {
    return (
      <div className="space-y-4">
        <BancaProductosModule
          initialBancaId={currentUserId ?? null}
          hideBancaSelector={true}
          onSaved={onRefresh}
        />
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h2 className="font-display text-2xl font-bold text-white">
            Catálogo Dinámico de Productos y Tipos de Juego
          </h2>
          <p className="mt-1 text-xs text-slate-300">
            Administra Animalitos, Triples, Tripletas, Terminales y nuevos tipos de juego
            configurando selecciones por jugada, multiplicadores, comisiones base y cupos.
          </p>
        </div>

        {canManage && (
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setShowBancaProductsModal(true)}
              className="inline-flex items-center gap-2 rounded-lg border border-cyan-400/35 bg-cyan-500/15 px-3.5 py-2 text-xs font-semibold text-cyan-100 transition-colors hover:bg-cyan-500/25 whitespace-nowrap shrink-0"
            >
              <PackageCheck className="h-4 w-4" />
              Productos por Banca
            </button>
            <button
              type="button"
              onClick={() => {
                resetGtForm();
                setGtSuccess(null);
                setShowGameTypesModal(true);
              }}
              className="inline-flex items-center gap-2 rounded-lg border border-indigo-400/35 bg-indigo-500/15 px-3.5 py-2 text-xs font-semibold text-indigo-100 transition-colors hover:bg-indigo-500/25 whitespace-nowrap shrink-0"
            >
              <Settings2 className="h-4 w-4" />
              Tipos de Juego ({gameTypes.length})
            </button>
            <button
              type="button"
              onClick={() => openCreateModal()}
              className="btn-emerald inline-flex items-center gap-2 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white transition-all whitespace-nowrap shrink-0"
            >
              <Plus className="h-4 w-4" />
              Agregar Producto / Lotería
            </button>
          </div>
        )}
      </div>

      {/* Dynamic Game-Type Filter Tabs */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
          <button
            type="button"
            onClick={() => setCategoryFilter('all')}
            className={`rounded-md px-3.5 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap ${
              categoryFilter === 'all'
                ? 'bg-[#283645] text-white shadow-xs'
                : 'text-slate-400 hover:text-white'
            }`}
          >
            Todos ({products.length})
          </button>
          {gameTypes.map((gt) => (
            <button
              key={gt.code}
              type="button"
              onClick={() => setCategoryFilter(gt.code)}
              className={`rounded-md px-3.5 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap ${
                categoryFilter === gt.code
                  ? 'bg-[#283645] text-white shadow-xs'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              {gt.name.split(' (')[0]} ({categoryCounts.get(gt.code) ?? 0})
            </button>
          ))}
        </div>

        {(migrationNeeded || tripletaCount === 0 || products.length < 15) && (
          <a
            href="/supabase/016_mhplay_full_catalog_sync_retention.sql"
            download="016_mhplay_full_catalog_sync_retention.sql"
            className="inline-flex items-center gap-1.5 rounded-lg border border-amber-400/35 bg-amber-500/10 px-3 py-1.5 text-xs font-semibold text-amber-200 hover:bg-amber-500/20"
          >
            <Download className="h-3.5 w-3.5" />
            Descargar SQL Catálogo Completo y Retención 15+ días (016)
          </a>
        )}
      </div>

      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <table className="w-full text-left text-sm">
          <thead className="border-b border-white/10 bg-white/[0.04] text-xs font-semibold text-slate-300">
            <tr>
              <th className="px-4 py-3.5">Producto</th>
              <th className="px-4 py-3.5">Tipo de Juego / Regla</th>
              <th className="px-4 py-3.5 text-right">Premiación</th>
              <th className="px-4 py-3.5">Sorteos</th>
              <th className="px-4 py-3.5">Estado</th>
              {canManage && <th className="px-4 py-3.5 text-right">Acciones</th>}
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.08]">
            {visibleProducts.length === 0 ? (
              <tr>
                <td colSpan={canManage ? 6 : 5} className="px-4 py-10 text-center text-xs text-slate-400">
                  No hay productos registrados en esta categoría. Puedes crear uno desde &quot;Agregar Producto / Lotería&quot;.
                </td>
              </tr>
            ) : (
              visibleProducts.map((product) => {
                const triple = isTripleProduct(product);
                const tripleta = isTripletaProduct(product);
                const terminal = isTerminalProduct(product);
                const reqSel = getRequiredSelections(product);
                const typeLabel = getProductGameTypeLabel(product);
                return (
                  <tr key={product.id} className="transition-colors hover:bg-white/[0.03]">
                    <td className="px-4 py-3.5">
                      <div className="font-semibold text-white">{product.name}</div>
                      <div className="text-xs text-slate-400">
                        Código <span className="font-mono text-slate-300">{product.code}</span> ·{' '}
                        {product.is_default === 1 ? 'Estándar' : 'Personalizado'}
                        {product.producto_referencia_nombre && (
                          <span className="text-amber-300">
                            {' '}
                            · Ref: {product.producto_referencia_nombre}
                          </span>
                        )}
                      </div>
                    </td>
                    <td className="px-4 py-3.5 text-xs">
                      <span
                        className={`inline-block rounded-md border px-2.5 py-0.5 font-semibold ${
                          tripleta
                            ? 'border-amber-400/40 bg-amber-500/15 text-amber-200'
                            : triple
                            ? 'border-indigo-400/35 bg-indigo-500/15 text-indigo-200'
                            : terminal
                            ? 'border-sky-400/35 bg-sky-500/15 text-sky-200'
                            : 'border-emerald-400/30 bg-emerald-500/10 text-emerald-200'
                        }`}
                      >
                        {typeLabel}
                      </span>
                      <div className="mt-1 font-mono text-[11px] text-slate-400 tabular-nums">
                        {reqSel} {reqSel === 1 ? 'selección' : 'selecciones'}
                        {!triple && !terminal && product.animals.length > 0
                          ? ` · ${product.animals.length} figuras`
                          : ''}
                        {(() => {
                          const imgCount = product.animals.filter((a) => Boolean(a.image_url)).length;
                          return imgCount > 0 ? ` · ${imgCount} img` : '';
                        })()}
                      </div>
                    </td>
                    <td className="px-4 py-3.5 text-right font-mono text-sm font-semibold text-emerald-300 tabular-nums">
                      {product.payout_multiplier}x
                    </td>
                    <td className="max-w-xs px-4 py-3.5 text-xs text-slate-300">
                      <div className="truncate font-mono tabular-nums">
                        {product.draw_times.length} sorteos (
                        {formatDrawTime12h(product.draw_times[0] || '')} –{' '}
                        {formatDrawTime12h(product.draw_times[product.draw_times.length - 1] || '')})
                      </div>
                    </td>
                    <td className="px-4 py-3.5 text-xs font-semibold">
                      {product.active === 1 ? (
                        <span className="inline-block rounded-md border border-emerald-400/30 bg-emerald-500/20 px-2.5 py-0.5 text-emerald-300">
                          Activo
                        </span>
                      ) : (
                        <span className="inline-block rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-0.5 text-slate-400">
                          Pausado
                        </span>
                      )}
                    </td>
                    {canManage && (
                      <td className="px-4 py-3.5 text-right">
                        <div className="inline-flex items-center gap-1.5">
                          {!triple && !terminal && (
                            <button
                              type="button"
                              onClick={() => openAnimalsModal(product)}
                              className="inline-flex items-center gap-1 rounded-md border border-cyan-400/35 bg-cyan-500/15 px-2.5 py-1 text-xs font-medium text-cyan-100 transition-colors hover:bg-cyan-500/25 whitespace-nowrap"
                              title="Configurar cantidad exacta e imágenes de este producto"
                            >
                              <ImageIcon className="h-3 w-3" />
                              Figuras
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => openEditModal(product)}
                            className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-medium text-slate-200 transition-colors hover:bg-white/[0.12] hover:text-white whitespace-nowrap"
                          >
                            <Pencil className="h-3 w-3" />
                            Editar
                          </button>
                          <button
                            type="button"
                            onClick={() => handleToggleActive(product)}
                            className={`inline-flex items-center gap-1 rounded-md border px-2.5 py-1 text-xs font-medium transition-colors whitespace-nowrap ${
                              product.active === 1
                                ? 'border-rose-400/35 bg-white/[0.05] text-slate-200 hover:bg-rose-500/15 hover:text-rose-200'
                                : 'border-emerald-400/35 bg-emerald-500/10 text-emerald-200 hover:bg-emerald-500/20'
                            }`}
                          >
                            <Power className="h-3.5 w-3.5" />
                            {product.active === 1 ? 'Pausar' : 'Activar'}
                          </button>
                        </div>
                      </td>
                    )}
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>

      {/* Create Product Modal */}
      {showModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface max-h-[92vh] w-full max-w-2xl overflow-y-auto rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <h3 className="font-display text-lg font-bold text-white">
                Agregar Nuevo Producto / Lotería
              </h3>
              <button
                type="button"
                onClick={() => setShowModal(false)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <form onSubmit={handleCreate} className="mt-4 space-y-4">
              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Tipo de Juego (Dinámico)
                </label>
                <div className="mt-1.5 grid grid-cols-2 gap-1.5 rounded-lg border border-white/10 bg-[#141e28] p-1 sm:grid-cols-4">
                  {activeGameTypes.map((gt) => (
                    <button
                      key={gt.id}
                      type="button"
                      onClick={() => applyGameTypeDefaults(gt)}
                      className={`rounded-md px-2.5 py-2 text-xs font-semibold transition-colors ${
                        selectedCreateGt?.id === gt.id
                          ? 'bg-[#283645] text-white shadow-xs'
                          : 'text-slate-400 hover:text-white'
                      }`}
                    >
                      <div>{gt.name.split(' (')[0]}</div>
                      <div className="font-mono text-[10px] text-slate-400">
                        {gt.selecciones_por_jugada} sel · {gt.multiplicador_defecto}x
                      </div>
                    </button>
                  ))}
                </div>
              </div>

              <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                <div className="sm:col-span-2">
                  <label className="block text-xs font-semibold text-slate-300">
                    Nombre de la Lotería / Producto
                  </label>
                  <input
                    type="text"
                    required
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    placeholder="Ej. Tripleta Selva Plus, Triple Caracas, Terminal Zulia"
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Código corto</label>
                  <input
                    type="text"
                    required
                    maxLength={8}
                    value={code}
                    onChange={(e) => setCode(e.target.value.toUpperCase())}
                    placeholder="Ej. TSP"
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm uppercase text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                  />
                </div>
              </div>

              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">
                    Conjunto de Números / Figuras
                  </label>
                  <select
                    value={animalSet}
                    onChange={(e) => setAnimalSet(e.target.value as AnimalSet)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                  >
                    <option value="standard_38">Animalitos Estándar (0, 00, 01–36)</option>
                    <option value="mega_40">Animalitos Mega 40 (0, 00, 01–40)</option>
                    <option value="extended_77">Animalitos Extendido (0, 00, 01–75)</option>
                    <option value="centena_100">Animalitos Centena (0, 00, 01–99)</option>
                    <option value="selva_103">Selva Plus (0–99 + Comodines A/B)</option>
                    <option value="triple_1000">Triples (000–999)</option>
                    <option value="terminal_100">Terminales (00–99)</option>
                    <option value="custom">Lista Personalizada</option>
                  </select>
                </div>

                <div>
                  <label className="block text-xs font-semibold text-slate-300">
                    Lotería de Referencia (para Tripletas / Terminales automáticos)
                  </label>
                  <select
                    value={productoReferenciaId}
                    onChange={(e) => handleSelectReferenceLottery(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                  >
                    <option value="">Ninguna (sorteo independiente)</option>
                    {referenceLotteryCandidates.map((ref) => (
                      <option key={ref.id} value={String(ref.id)}>
                        {ref.name} ({ref.code})
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Selecciones</label>
                  <input
                    type="number"
                    required
                    min={1}
                    max={10}
                    value={seleccionesPorJugada}
                    onChange={(e) => setSeleccionesPorJugada(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Premio (x)</label>
                  <input
                    type="number"
                    required
                    min={1}
                    max={10000}
                    value={multiplier}
                    onChange={(e) => setMultiplier(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Com. base %</label>
                  <input
                    type="number"
                    required
                    min={0}
                    max={100}
                    step="0.5"
                    value={comisionBasePct}
                    onChange={(e) => setComisionBasePct(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Cupo base</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={cupoBaseMax}
                    onChange={(e) => setCupoBaseMax(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Mínimo</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={minBet}
                    onChange={(e) => setMinBet(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Máximo ({currency})</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={maxBet}
                    onChange={(e) => setMaxBet(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
              </div>

              {animalSet === 'custom' && (
                <div>
                  <label className="block text-xs font-semibold text-slate-300">
                    Elementos personalizados (formato{' '}
                    <code className="font-mono text-emerald-300">número:Nombre</code>, uno por
                    línea)
                  </label>
                  <textarea
                    rows={4}
                    value={customAnimalsText}
                    onChange={(e) => setCustomAnimalsText(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
              )}

              <div>
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <label className="block text-xs font-semibold text-slate-300">
                    Horarios de Sorteo (formato 24h separados por coma)
                  </label>
                  <div className="flex items-center gap-1.5 text-[11px]">
                    <button
                      type="button"
                      onClick={() => setDrawTimesText(TRIPLE_HOURS_3)}
                      className="rounded border border-white/15 bg-white/[0.05] px-2 py-0.5 text-slate-300 hover:text-white"
                    >
                      3 sorteos (1/4/7 PM)
                    </button>
                    <button
                      type="button"
                      onClick={() => setDrawTimesText(TRIPLE_HOURS_ZULIA)}
                      className="rounded border border-white/15 bg-white/[0.05] px-2 py-0.5 text-slate-300 hover:text-white"
                    >
                      Zulia (12:45/4:45/7:05)
                    </button>
                    <button
                      type="button"
                      onClick={() => setDrawTimesText(HOURS_ON_THE_HOUR)}
                      className="rounded border border-white/15 bg-white/[0.05] px-2 py-0.5 text-slate-300 hover:text-white"
                    >
                      Cada hora (9AM–7PM)
                    </button>
                  </div>
                </div>
                <input
                  type="text"
                  required
                  value={drawTimesText}
                  onChange={(e) => setDrawTimesText(e.target.value)}
                  className="mt-1.5 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                />
              </div>

              {error && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3.5 py-2 text-xs font-medium text-rose-200">
                  {error}
                </div>
              )}

              <div className="flex items-center justify-end gap-3 border-t border-white/10 pt-4">
                <button
                  type="button"
                  onClick={() => setShowModal(false)}
                  className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  Cancelar
                </button>
                <button
                  type="submit"
                  disabled={submitting}
                  className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-60"
                >
                  {submitting ? 'Guardando...' : 'Guardar Producto'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Edit Product Modal */}
      {editingProduct && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface max-h-[90vh] w-full max-w-xl overflow-y-auto rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <h3 className="font-display text-lg font-bold text-white">
                Editar {editingProduct.name} ({editingProduct.code})
              </h3>
              <button
                type="button"
                onClick={() => setEditingProduct(null)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <form onSubmit={handleSaveEdit} className="mt-4 space-y-4">
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Nombre</label>
                  <input
                    type="text"
                    required
                    value={editName}
                    onChange={(e) => setEditName(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Tipo de Juego</label>
                  <select
                    value={editGameTypeId}
                    onChange={(e) => setEditGameTypeId(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                  >
                    {gameTypes.map((gt) => (
                      <option key={gt.id} value={String(gt.id)}>
                        {gt.name} ({gt.selecciones_por_jugada} sel.)
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Premio (x)</label>
                  <input
                    type="number"
                    required
                    min={1}
                    max={10000}
                    value={editMult}
                    onChange={(e) => setEditMult(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Selecciones</label>
                  <input
                    type="number"
                    required
                    min={1}
                    max={10}
                    value={editSelecciones}
                    onChange={(e) => setEditSelecciones(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Com. base %</label>
                  <input
                    type="number"
                    required
                    min={0}
                    max={100}
                    step="0.5"
                    value={editComisionBase}
                    onChange={(e) => setEditComisionBase(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Cupo base</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={editCupoBase}
                    onChange={(e) => setEditCupoBase(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Mínimo</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={editMinBet}
                    onChange={(e) => setEditMinBet(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Máximo</label>
                  <input
                    type="number"
                    required
                    min={1}
                    value={editMaxBet}
                    onChange={(e) => setEditMaxBet(e.target.value)}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Lotería de Referencia (para premiación en cascada)
                </label>
                <select
                  value={editRefProdId}
                  onChange={(e) => setEditRefProdId(e.target.value)}
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                >
                  <option value="">Ninguna (sorteo independiente)</option>
                  {referenceLotteryCandidates
                    .filter((ref) => ref.id !== editingProduct.id)
                    .map((ref) => (
                      <option key={ref.id} value={String(ref.id)}>
                        {ref.name} ({ref.code})
                      </option>
                    ))}
                </select>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Horarios de Sorteo (formato 24h separados por coma)
                </label>
                <input
                  type="text"
                  required
                  value={editDrawTimes}
                  onChange={(e) => setEditDrawTimes(e.target.value)}
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                />
              </div>

              {editError && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs font-medium text-rose-200">
                  {editError}
                </div>
              )}

              <div className="flex justify-end gap-3 border-t border-white/10 pt-4">
                <button
                  type="button"
                  onClick={() => setEditingProduct(null)}
                  className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  Cancelar
                </button>
                <button
                  type="submit"
                  disabled={editSaving}
                  className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-60"
                >
                  {editSaving ? 'Guardando...' : 'Guardar Cambios'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Dynamic Game Types Management Modal */}
      {showGameTypesModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-xs">
          <div className="glass-surface max-h-[92vh] w-full max-w-4xl overflow-y-auto rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <div className="flex items-center gap-2">
                <Layers className="h-5 w-5 text-indigo-400" />
                <h3 className="font-display text-lg font-bold text-white">
                  Arquitectura Dinámica de Tipos de Juego
                </h3>
              </div>
              <button
                type="button"
                onClick={() => setShowGameTypesModal(false)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="mt-4 grid grid-cols-1 gap-5 lg:grid-cols-12">
              {/* List */}
              <div className="space-y-2 lg:col-span-6">
                <div className="flex items-center justify-between">
                  <h4 className="text-xs font-bold uppercase tracking-wide text-slate-300">
                    Tipos registrados ({gameTypes.length})
                  </h4>
                  <button
                    type="button"
                    onClick={resetGtForm}
                    className="text-xs font-semibold text-emerald-300 hover:underline"
                  >
                    + Nuevo tipo
                  </button>
                </div>
                <div className="max-h-[420px] space-y-2 overflow-y-auto pr-1">
                  {gameTypes.map((gt) => (
                    <div
                      key={gt.id}
                      className={`rounded-lg border p-3 text-xs ${
                        editingGtId === gt.id
                          ? 'border-indigo-400 bg-indigo-500/15'
                          : 'border-white/10 bg-[#0b131b]'
                      }`}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <div>
                          <span className="font-bold text-white">{gt.name}</span>{' '}
                          <span className="font-mono text-[11px] text-slate-400">({gt.code})</span>
                        </div>
                        <button
                          type="button"
                          onClick={() => startEditGt(gt)}
                          className="inline-flex items-center gap-1 rounded border border-white/15 bg-white/[0.06] px-2 py-0.5 text-[11px] font-medium text-slate-200 hover:bg-white/[0.12]"
                        >
                          <Pencil className="h-3 w-3" />
                          Editar
                        </button>
                      </div>
                      {gt.description && (
                        <p className="mt-1 text-[11px] text-slate-400">{gt.description}</p>
                      )}
                      <div className="mt-2 flex flex-wrap gap-2 font-mono text-[10px] text-slate-300">
                        <span>{gt.selecciones_por_jugada} sel.</span>
                        <span>· {gt.multiplicador_defecto}x</span>
                        <span>· Com {gt.comision_base_pct}%</span>
                        <span>· Cupo {gt.cupo_base_max}</span>
                        <span>· {EVAL_MODE_LABELS[gt.modo_evaluacion]}</span>
                      </div>
                    </div>
                  ))}
                </div>
              </div>

              {/* Form */}
              <form
                onSubmit={handleSaveGameType}
                className="space-y-3 rounded-xl border border-white/10 bg-[#0b131b] p-4 lg:col-span-6"
              >
                <div className="text-xs font-bold uppercase tracking-wide text-emerald-300">
                  {editingGtId ? 'Editar Reglas de Tipo de Juego' : 'Crear Nuevo Tipo de Juego'}
                </div>

                <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Código</label>
                    <input
                      type="text"
                      required
                      disabled={editingGtId !== null}
                      value={gtCode}
                      onChange={(e) => setGtCode(e.target.value.toUpperCase())}
                      placeholder="DUPLAS"
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 font-mono text-xs uppercase text-white disabled:opacity-60"
                    />
                  </div>
                  <div className="sm:col-span-2">
                    <label className="block text-[11px] font-semibold text-slate-300">Nombre</label>
                    <input
                      type="text"
                      required
                      value={gtName}
                      onChange={(e) => setGtName(e.target.value)}
                      placeholder="Ej. Duplas (2 Selecciones)"
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 text-xs text-white"
                    />
                  </div>
                </div>

                <div>
                  <label className="block text-[11px] font-semibold text-slate-300">Descripción</label>
                  <input
                    type="text"
                    value={gtDesc}
                    onChange={(e) => setGtDesc(e.target.value)}
                    placeholder="Reglas generales de este tipo de juego..."
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 text-xs text-white"
                  />
                </div>

                <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Selecciones</label>
                    <input
                      type="number"
                      min={1}
                      max={10}
                      required
                      value={gtSelections}
                      onChange={(e) => setGtSelections(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 font-mono text-xs text-white"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Pago (x)</label>
                    <input
                      type="number"
                      min={1}
                      max={10000}
                      required
                      value={gtMult}
                      onChange={(e) => setGtMult(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 font-mono text-xs text-white"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Com. %</label>
                    <input
                      type="number"
                      min={0}
                      max={100}
                      step="0.5"
                      required
                      value={gtComision}
                      onChange={(e) => setGtComision(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 font-mono text-xs text-white"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Cupo máx.</label>
                    <input
                      type="number"
                      min={1}
                      required
                      value={gtCupo}
                      onChange={(e) => setGtCupo(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 font-mono text-xs text-white"
                    />
                  </div>
                </div>

                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">
                      Formato de Número
                    </label>
                    <select
                      value={gtFormato}
                      onChange={(e) => setGtFormato(e.target.value as GameNumberFormat)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 text-xs text-white"
                    >
                      {(Object.keys(FORMAT_LABELS) as GameNumberFormat[]).map((fmt) => (
                        <option key={fmt} value={fmt}>
                          {FORMAT_LABELS[fmt]}
                        </option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">
                      Evaluación de Premios
                    </label>
                    <select
                      value={gtEvalMode}
                      onChange={(e) => setGtEvalMode(e.target.value as GameEvaluationMode)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#141e28] px-2.5 py-1.5 text-xs text-white"
                    >
                      {(Object.keys(EVAL_MODE_LABELS) as GameEvaluationMode[]).map((mode) => (
                        <option key={mode} value={mode}>
                          {EVAL_MODE_LABELS[mode]}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                <div className="flex flex-wrap gap-4 pt-1 text-xs text-slate-300">
                  <label className="inline-flex cursor-pointer items-center gap-1.5">
                    <input
                      type="checkbox"
                      checked={gtOrdenImporta}
                      onChange={(e) => setGtOrdenImporta(e.target.checked)}
                      className="accent-emerald-500"
                    />
                    El orden importa
                  </label>
                  <label className="inline-flex cursor-pointer items-center gap-1.5">
                    <input
                      type="checkbox"
                      checked={gtPermiteRepetidos}
                      onChange={(e) => setGtPermiteRepetidos(e.target.checked)}
                      className="accent-emerald-500"
                    />
                    Permite repetidos
                  </label>
                  <label className="inline-flex cursor-pointer items-center gap-1.5">
                    <input
                      type="checkbox"
                      checked={gtActivo}
                      onChange={(e) => setGtActivo(e.target.checked)}
                      className="accent-emerald-500"
                    />
                    Activo
                  </label>
                </div>

                {gtError && (
                  <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs text-rose-200">
                    {gtError}
                  </div>
                )}
                {gtSuccess && (
                  <div className="rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-3 py-2 text-xs text-emerald-200">
                    {gtSuccess}
                  </div>
                )}

                <div className="flex justify-end gap-2 pt-2">
                  {editingGtId && (
                    <button
                      type="button"
                      onClick={resetGtForm}
                      className="rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 text-xs font-semibold text-slate-200"
                    >
                      Cancelar edición
                    </button>
                  )}
                  <button
                    type="submit"
                    disabled={gtSaving}
                    className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-1.5 text-xs font-semibold text-white disabled:opacity-60"
                  >
                    {gtSaving ? 'Guardando...' : editingGtId ? 'Actualizar Tipo' : 'Crear Tipo'}
                  </button>
                </div>
              </form>
            </div>
          </div>
        </div>
      )}

      {animalsModalProduct && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-xs">
          <div className="glass-surface flex max-h-[92vh] w-full max-w-4xl flex-col rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 pb-3">
              <div>
                <h3 className="font-display text-lg font-bold text-white">
                  Figuras e Imágenes — {animalsModalProduct.name} ({animalsModalProduct.code})
                </h3>
                <p className="mt-0.5 text-xs text-slate-300">
                  Cantidad exacta: <span className="font-mono font-bold text-emerald-300">{draftAnimals.length}</span> figuras ·{' '}
                  <span className="font-mono font-bold text-cyan-300">
                    {draftAnimals.filter((a) => Boolean(a.image_url)).length}
                  </span>{' '}
                  con imagen (compresión WebP compacta; las que no tengan imagen se muestran solo con número y nombre).
                  {animalsLoading && (
                    <span className="ml-2 text-amber-300">Cargando imágenes del servidor...</span>
                  )}
                </p>
              </div>
              <button
                type="button"
                onClick={() => {
                  animalsModalIdRef.current = null;
                  setAnimalsModalProduct(null);
                }}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            {/* Toolbar: Bulk upload + presets + search */}
            <div className="mt-3 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-white/10 bg-[#0b131b] p-3">
              <div className="flex flex-wrap items-center gap-2">
                <label className="inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-cyan-400/40 bg-cyan-500/20 px-3 py-1.5 text-xs font-semibold text-cyan-100 hover:bg-cyan-500/30">
                  <Upload className="h-3.5 w-3.5" />
                  Subir imágenes en lote (ej. 01.png, 02.png...)
                  <input
                    type="file"
                    multiple
                    accept="image/*"
                    className="hidden"
                    onChange={(e) => {
                      void handleBulkUploadAnimalImages(e.target.files);
                      e.target.value = '';
                    }}
                  />
                </label>

                <button
                  type="button"
                  onClick={() => {
                    setDraftAnimals((prev) => prev.map((a) => ({...a, image_url: null})));
                    setAnimalsSuccess('Se quitaron todas las imágenes de la vista previa (solo números).');
                  }}
                  className="rounded-lg border border-white/15 bg-white/[0.05] px-2.5 py-1.5 text-[11px] font-semibold text-slate-300 hover:bg-white/[0.1]"
                >
                  Quitar todas las imágenes
                </button>
              </div>

              <div className="flex flex-wrap items-center gap-1 text-[11px]">
                <span className="mr-1 text-slate-400">Plantillas:</span>
                {[
                  {label: '38', list: STANDARD_38_ANIMALITOS},
                  {label: '40', list: MEGA_40_ANIMALITOS},
                  {label: '57', list: LOTO_CHAIMA_57_ANIMALITOS},
                  {label: '77', list: EXTENDED_77_ANIMALITOS},
                  {label: '100', list: CENTENA_100_ANIMALITOS},
                  {label: '103', list: SELVA_PLUS_103_ANIMALITOS},
                ].map((preset) => (
                  <button
                    key={preset.label}
                    type="button"
                    onClick={() => applyPresetToDraftAnimals(preset.list)}
                    className="rounded border border-white/15 bg-white/[0.05] px-2 py-0.5 font-mono text-slate-200 hover:bg-white/[0.12]"
                  >
                    {preset.label}
                  </button>
                ))}
              </div>
            </div>

            {/* Add single figure + filter */}
            <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2">
              <div className="flex flex-wrap items-center gap-1.5">
                <input
                  type="text"
                  value={newFigNum}
                  onChange={(e) => setNewFigNum(e.target.value)}
                  placeholder="No. (ej. 37)"
                  className="w-24 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white"
                />
                <input
                  type="text"
                  value={newFigName}
                  onChange={(e) => setNewFigName(e.target.value)}
                  placeholder="Nombre (ej. Tortuga)"
                  className="w-40 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white"
                />
                <input
                  type="number"
                  value={newFigMult}
                  onChange={(e) => setNewFigMult(e.target.value)}
                  placeholder="Mult. opc."
                  className="w-24 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white"
                />
                <button
                  type="button"
                  onClick={handleAddDraftAnimal}
                  className="inline-flex items-center gap-1 rounded-lg border border-emerald-400/35 bg-emerald-500/20 px-3 py-1.5 text-xs font-semibold text-emerald-100 hover:bg-emerald-500/30"
                >
                  <Plus className="h-3.5 w-3.5" />
                  Agregar
                </button>
              </div>

              <input
                type="text"
                value={animalsSearch}
                onChange={(e) => setAnimalsSearch(e.target.value)}
                placeholder="Filtrar número o nombre..."
                className="w-52 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white"
              />
            </div>

            {/* Figures list */}
            <div className="mt-3 min-h-0 flex-1 overflow-y-auto rounded-lg border border-white/10 bg-[#0b131b]">
              <table className="w-full text-left text-xs">
                <thead className="sticky top-0 z-10 border-b border-white/10 bg-[#141e28] text-[11px] font-semibold text-slate-300">
                  <tr>
                    <th className="px-3 py-2 w-14">Vista</th>
                    <th className="px-2 py-2 w-20">Número</th>
                    <th className="px-2 py-2 w-40">Nombre</th>
                    <th className="px-2 py-2 w-20">Pago x</th>
                    <th className="px-2 py-2">URL de Imagen o Archivo Subido</th>
                    <th className="px-3 py-2 text-right w-40">Acción</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-white/[0.06]">
                  {draftAnimals
                    .map((item, idx) => ({item, idx}))
                    .filter(({item}) => {
                      const q = animalsSearch.trim().toLowerCase();
                      if (!q) return true;
                      return (
                        item.number.toLowerCase().includes(q) ||
                        item.name.toLowerCase().includes(q)
                      );
                    })
                    .map(({item, idx}) => (
                      <tr key={`${idx}-${item.number}`} className="hover:bg-white/[0.03]">
                        <td className="px-3 py-1.5">
                          {item.image_url ? (
                            <img
                              src={item.image_url}
                              alt={item.name}
                              referrerPolicy="no-referrer"
                              className="h-9 w-9 rounded-full border border-cyan-400/50 bg-[#141e28] object-cover"
                            />
                          ) : (
                            <div className="flex h-9 w-9 items-center justify-center rounded-full border border-white/15 bg-[#182032] font-mono text-[11px] font-bold text-slate-300">
                              {item.number}
                            </div>
                          )}
                        </td>
                        <td className="px-2 py-1.5">
                          <input
                            type="text"
                            value={item.number}
                            onChange={(e) =>
                              setDraftAnimals((prev) =>
                                prev.map((el, i) =>
                                  i === idx ? {...el, number: e.target.value} : el
                                )
                              )
                            }
                            className="w-16 rounded border border-white/15 bg-[#141e28] px-2 py-1 font-mono text-xs text-white"
                          />
                        </td>
                        <td className="px-2 py-1.5">
                          <input
                            type="text"
                            value={item.name}
                            onChange={(e) =>
                              setDraftAnimals((prev) =>
                                prev.map((el, i) =>
                                  i === idx ? {...el, name: e.target.value} : el
                                )
                              )
                            }
                            className="w-full rounded border border-white/15 bg-[#141e28] px-2 py-1 text-xs text-white"
                          />
                        </td>
                        <td className="px-2 py-1.5">
                          <input
                            type="number"
                            value={item.multiplier ?? ''}
                            placeholder="-"
                            onChange={(e) => {
                              const val = Number(e.target.value);
                              setDraftAnimals((prev) =>
                                prev.map((el, i) =>
                                  i === idx
                                    ? {
                                        ...el,
                                        multiplier:
                                          e.target.value && Number.isFinite(val) && val > 0
                                            ? val
                                            : undefined,
                                      }
                                    : el
                                )
                              );
                            }}
                            className="w-16 rounded border border-white/15 bg-[#141e28] px-2 py-1 font-mono text-xs text-white"
                          />
                        </td>
                        <td className="px-2 py-1.5">
                          <input
                            type="text"
                            value={
                              item.image_url?.startsWith('data:')
                                ? '[Imagen subida lista]'
                                : item.image_url ?? ''
                            }
                            readOnly={Boolean(item.image_url?.startsWith('data:'))}
                            onChange={(e) =>
                              setDraftAnimals((prev) =>
                                prev.map((el, i) =>
                                  i === idx ? {...el, image_url: e.target.value || null} : el
                                )
                              )
                            }
                            placeholder="https://... o sube archivo →"
                            className="w-full rounded border border-white/15 bg-[#141e28] px-2 py-1 font-mono text-[11px] text-slate-200"
                          />
                        </td>
                        <td className="px-3 py-1.5 text-right">
                          <div className="inline-flex items-center gap-1">
                            <label className="cursor-pointer rounded border border-cyan-400/35 bg-cyan-500/15 px-2 py-1 text-[11px] font-medium text-cyan-100 hover:bg-cyan-500/25">
                              Subir
                              <input
                                type="file"
                                accept="image/*"
                                className="hidden"
                                onChange={(e) => {
                                  void handleSingleUploadAnimalImage(idx, e.target.files?.[0]);
                                  e.target.value = '';
                                }}
                              />
                            </label>
                            {item.image_url && (
                              <button
                                type="button"
                                onClick={() =>
                                  setDraftAnimals((prev) =>
                                    prev.map((el, i) =>
                                      i === idx ? {...el, image_url: null} : el
                                    )
                                  )
                                }
                                className="rounded border border-white/15 bg-white/[0.06] px-2 py-1 text-[11px] text-slate-300 hover:bg-white/[0.12]"
                              >
                                Quitar
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() =>
                                setDraftAnimals((prev) => prev.filter((_, i) => i !== idx))
                              }
                              className="rounded border border-rose-400/30 bg-rose-500/10 p-1 text-rose-300 hover:bg-rose-500/20"
                              title="Eliminar figura de este producto"
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                            </button>
                          </div>
                        </td>
                      </tr>
                    ))}
                </tbody>
              </table>
            </div>

            {animalsError && (
              <div className="mt-3 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs text-rose-200">
                <span>{animalsError}</span>
                {animalsSqlNeeded && (
                  <a
                    href="/supabase/017_mhplay_product_animals_images.sql"
                    download="017_mhplay_product_animals_images.sql"
                    className="inline-flex items-center gap-1 rounded border border-amber-400/40 bg-amber-500/20 px-2.5 py-1 font-semibold text-amber-100 hover:bg-amber-500/30"
                  >
                    <Download className="h-3.5 w-3.5" />
                    Descargar SQL 017
                  </a>
                )}
              </div>
            )}

            {animalsSuccess && (
              <div className="mt-3 rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-3 py-2 text-xs text-emerald-200">
                {animalsSuccess}
              </div>
            )}

            <div className="mt-4 flex justify-end gap-3 border-t border-white/10 pt-3">
              <button
                type="button"
                onClick={() => setAnimalsModalProduct(null)}
                className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
              >
                Cancelar
              </button>
              <button
                type="button"
                disabled={animalsSaving}
                onClick={() => void handleSaveAnimalsModal()}
                className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-60"
              >
                {animalsSaving ? 'Guardando...' : 'Guardar Figuras e Imágenes'}
              </button>
            </div>
          </div>
        </div>
      )}

      {showBancaProductsModal && (
        <BancaProductosModule
          onClose={() => setShowBancaProductsModal(false)}
          onSaved={onRefresh}
        />
      )}
    </div>
  );
};
