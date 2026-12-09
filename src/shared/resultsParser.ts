import type {ApiProviderType, ConciliacionEstado, ExtractedDrawItem} from './animalitos';

export function getCaracasTodayISO(date: Date = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'America/Caracas',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(date);
    const y = parts.find((p) => p.type === 'year')?.value;
    const m = parts.find((p) => p.type === 'month')?.value;
    const d = parts.find((p) => p.type === 'day')?.value;
    if (y && m && d) return `${y}-${m}-${d}`;
  } catch {
    // Fallback below if Intl timeZone is unavailable
  }
  const shifted = new Date(date.getTime() - 4 * 60 * 60 * 1000);
  return shifted.toISOString().slice(0, 10);
}

export function getCaracasCurrentTime(date: Date = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-GB', {
      timeZone: 'America/Caracas',
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
    }).formatToParts(date);
    const h = parts.find((p) => p.type === 'hour')?.value;
    const m = parts.find((p) => p.type === 'minute')?.value;
    if (h && m) return `${h}:${m}`;
  } catch {
    // Fallback
  }
  const shifted = new Date(date.getTime() - 4 * 60 * 60 * 1000);
  return shifted.toISOString().slice(11, 16);
}

export function isPrivateOrBlockedIpHost(host: string): boolean {
  const clean = host.replace(/^\[|\]$/g, '').replace(/^::ffff:/i, '').toLowerCase();
  if (
    clean === '::' ||
    clean === '::1' ||
    clean === '0.0.0.0' ||
    clean.startsWith('127.') ||
    clean.startsWith('10.') ||
    clean.startsWith('192.168.') ||
    clean.startsWith('169.254.') ||
    clean.startsWith('fc') ||
    clean.startsWith('fd') ||
    clean.startsWith('fe80:')
  ) {
    return true;
  }
  const parts = clean.split('.').map((p) => Number.parseInt(p, 10));
  if (parts.length === 4 && parts.every((n) => !Number.isNaN(n) && n >= 0 && n <= 255)) {
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return true;
    if (parts[0] === 100 && parts[1] >= 64 && parts[1] <= 127) return true;
  }
  return false;
}

export function validateOutboundHttpUrl(rawUrl: string): URL {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl.trim());
  } catch {
    throw new Error('URL de Endpoint inválida.');
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new Error('Solo se permiten URLs con protocolo http:// o https://.');
  }
  const host = parsed.hostname.toLowerCase();
  if (
    !host ||
    host === 'localhost' ||
    host.endsWith('.localhost') ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    host === 'metadata.google.internal' ||
    isPrivateOrBlockedIpHost(host)
  ) {
    throw new Error('Destino no permitido por política de seguridad.');
  }
  return parsed;
}

export function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&aacute;/g, 'á')
    .replace(/&eacute;/g, 'é')
    .replace(/&iacute;/g, 'í')
    .replace(/&oacute;/g, 'ó')
    .replace(/&uacute;/g, 'ú')
    .replace(/&Aacute;/g, 'Á')
    .replace(/&Eacute;/g, 'É')
    .replace(/&Iacute;/g, 'Í')
    .replace(/&Oacute;/g, 'Ó')
    .replace(/&Uacute;/g, 'Ú')
    .replace(/&ntilde;/g, 'ñ')
    .replace(/&Ntilde;/g, 'Ñ')
    .replace(/&uuml;/g, 'ü')
    .replace(/&Uuml;/g, 'Ü')
    .replace(/&#(\d+);/g, (_m, dec) => String.fromCharCode(Number.parseInt(dec, 10) || 32))
    .replace(/&#x([0-9a-f]+);/gi, (_m, hex) => String.fromCharCode(Number.parseInt(hex, 16) || 32));
}

export function stripHtmlTags(raw: string): string {
  return decodeHtmlEntities(raw.replace(/<[^>]+>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim();
}

export function normalizeLookupKey(raw: string): string {
  return decodeHtmlEntities(raw)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

export function normalizeTimeTo24h(raw: string): string | null {
  const clean = decodeHtmlEntities(raw)
    .replace(/\./g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .toUpperCase();
  const match = clean.match(/^(\d{1,2}):(\d{2})(?::\d{2})?\s*(A\s*M|P\s*M|AM|PM)?$/);
  if (!match) return null;
  let h = Number.parseInt(match[1], 10);
  const m = match[2];
  const minNum = Number.parseInt(m, 10);
  if (Number.isNaN(h) || Number.isNaN(minNum) || minNum < 0 || minNum > 59) return null;
  const ampm = match[3] ? match[3].replace(/\s+/g, '') : '';
  if (ampm === 'PM' && h < 12) h += 12;
  if (ampm === 'AM' && h === 12) h = 0;
  if (h < 0 || h > 23) return null;
  return `${String(h).padStart(2, '0')}:${m}`;
}

export type SourceCategoryHint = 'animalitos' | 'loterias' | 'mixed';

const ANIMALITO_ALIASES: [string, string][] = [
  ['lotto activo rd internacional', 'LAI'],
  ['lotto activo rd int', 'LAI'],
  ['lotto internacional', 'LAI'],
  ['lotto activo rdominicana', 'LARD'],
  ['lotto activo dominicana', 'LARD'],
  ['lotto activo 2', 'LA2'],
  ['monje millonario', 'LA2'],
  ['lotto activo', 'LA'],
  ['la granjita', 'GR'],
  ['el guacharito millonario', 'GU'],
  ['guacharito millonario', 'GU'],
  ['el guacharito', 'GU'],
  ['guacharito', 'GU'],
  ['guacharo activo', 'GA'],
  ['selva plus', 'SP'],
  ['centena plus', 'CP'],
  ['cantera plus', 'CP'],
  ['mega animal 40', 'MA40'],
  ['mega animal', 'MA40'],
  ['centena animalitos', 'CA'],
  ['cinturon animalitos', 'CA'],
  ['culebra animalitos', 'CA'],
  ['chance con animalitos b', 'CHB'],
  ['chance con animalitos a', 'CHA'],
  ['chance con animalitos', 'CHA'],
  ['ruleta activa', 'RA'],
  ['ruleta royal', 'RR'],
  ['granja millonaria granjazo', 'GMZ'],
  ['granjazo', 'GMZ'],
  ['granja millonaria', 'GM'],
  ['granja millionaria', 'GM'],
  ['la ricachona', 'LRA'],
  ['jungla millonaria', 'JM'],
  ['loto chaima', 'LC'],
  ['el arrejuntao', 'ARJ'],
  ['tropi gana', 'TGN'],
  ['gatazo', 'GTZ'],
  ['lotto gato', 'LGT'],
  ['animalitos del oriente fieras', 'AOF'],
  ['animalitos oriente fieras', 'AOF'],
  ['oriente fieras', 'AOF'],
  ['animalitos del oriente bichitos', 'AOB'],
  ['animalitos oriente bichitos', 'AOB'],
  ['oriente bichitos', 'AOB'],
  ['animalitos del oriente mascotas', 'AOM'],
  ['animalitos oriente mascotas', 'AOM'],
  ['oriente mascotas', 'AOM'],
  ['triple popular', 'TPP'],
];

const LOTERIA_ALIASES: [string, string][] = [
  ['terminal la granjita', 'TMG'],
  ['terminal trio', 'TMT'],
  ['la ruca', 'LRC'],
  ['trio activo el patronus', 'TA'],
  ['el patronus', 'TA'],
  ['trio activo', 'TA'],
  ['triple facil', 'TF'],
  ['triple zulia', 'TZ'],
  ['triple chance en linea', 'TC'],
  ['chance en linea', 'TC'],
  ['triple chance', 'TC'],
  ['triple zamorano', 'TZM'],
  ['triple zamora', 'TZM'],
  ['triple tachira', 'TT'],
  ['triple dorado', 'TDR'],
  ['triple caracas', 'TCC'],
  ['triple caliente', 'TCL'],
  ['la ricachona', 'LRT'],
  ['triple centena', 'TPC'],
  ['triple lago', 'TLG'],
  ['triple gana', 'TGN3'],
  ['triple gato', 'TGT3'],
  ['triple fortuna', 'TFT'],
  ['super gana', 'SGN'],
  ['napa gana', 'NPG'],
  ['triple popular', 'TPL'],
  ['el arrejuntao', 'ARJ3'],
];

function inferCategoryHint(url: string, rawBody: string, tipo?: ApiProviderType): SourceCategoryHint {
  const lowerUrl = url.toLowerCase();
  if (lowerUrl.includes('/animalitos')) return 'animalitos';
  if (lowerUrl.includes('/loterias') || lowerUrl.includes('/loteria/resultados')) return 'loterias';
  if (tipo === 'loteriadehoy' || /title-center/i.test(rawBody)) {
    if (/class="resultados"/i.test(rawBody) && !/title-center/i.test(rawBody)) return 'loterias';
    if (/title-center/i.test(rawBody) && !/class="resultados"/i.test(rawBody)) return 'animalitos';
  }
  if (/lc-tile-animal/i.test(rawBody)) return 'animalitos';
  if (/lc-table/i.test(rawBody)) return 'loterias';
  return 'mixed';
}

export function resolveExternalProductCode(
  rawTitle: string,
  category: SourceCategoryHint,
  customMapping?: Record<string, string>
): {productCode: string; externalKey: string} | null {
  const norm = normalizeLookupKey(rawTitle);
  if (!norm) return null;

  const customEntries = Object.entries(customMapping || {})
    .map(([k, v]) => [normalizeLookupKey(k), String(v).trim().toUpperCase()] as [string, string])
    .filter(([k, v]) => k.length > 0 && v.length > 0)
    .sort((a, b) => b[0].length - a[0].length);

  for (const [k, code] of customEntries) {
    if (norm === k) return {productCode: code, externalKey: rawTitle.trim()};
  }
  for (const [k, code] of customEntries) {
    if (norm.includes(k)) return {productCode: code, externalKey: rawTitle.trim()};
  }

  const primaryDict =
    category === 'loterias'
      ? [...LOTERIA_ALIASES, ...ANIMALITO_ALIASES]
      : [...ANIMALITO_ALIASES, ...LOTERIA_ALIASES];
  const sorted = [...primaryDict].sort((a, b) => b[0].length - a[0].length);

  for (const [alias, code] of sorted) {
    if (norm === alias) return {productCode: code, externalKey: rawTitle.trim()};
  }
  for (const [alias, code] of sorted) {
    if (norm.includes(alias)) return {productCode: code, externalKey: rawTitle.trim()};
  }

  if (/^[A-Z0-9]{2,8}$/.test(rawTitle.trim().toUpperCase())) {
    return {productCode: rawTitle.trim().toUpperCase(), externalKey: rawTitle.trim()};
  }
  return null;
}

const SPANISH_MONTHS: Record<string, string> = {
  enero: '01',
  febrero: '02',
  marzo: '03',
  abril: '04',
  mayo: '05',
  junio: '06',
  julio: '07',
  agosto: '08',
  septiembre: '09',
  setiembre: '09',
  octubre: '10',
  noviembre: '11',
  diciembre: '12',
};

export function parseSpanishDateISO(raw: string): string | null {
  const norm = normalizeLookupKey(raw);
  const m = norm.match(
    /\b([0-3]?\d)\s+de\s+(enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre)\s+(?:de|del)\s+(20\d{2})\b/
  );
  if (!m) return null;
  const dd = m[1].padStart(2, '0');
  const mm = SPANISH_MONTHS[m[2]];
  const yyyy = m[3];
  if (!mm) return null;
  return `${yyyy}-${mm}-${dd}`;
}

export function detectHtmlDateISO(rawBody: string, fallbackDate: string): string {
  const inputVal = rawBody.match(/name=["']fecha["'][^>]*value=["'](\d{4}-\d{2}-\d{2})["']/i);
  if (inputVal) return inputVal[1];

  const dmyMatch = rawBody.match(/\b([0-3]?\d)\/([01]?\d)\/(20\d{2})\b/);
  if (dmyMatch) {
    const dd = dmyMatch[1].padStart(2, '0');
    const mm = dmyMatch[2].padStart(2, '0');
    const yyyy = dmyMatch[3];
    return `${yyyy}-${mm}-${dd}`;
  }
  const isoMatch = rawBody.match(/\b(20\d{2}-\d{2}-\d{2})\b/);
  if (isoMatch) return isoMatch[1];

  const esDate = parseSpanishDateISO(rawBody);
  if (esDate) return esDate;

  return fallbackDate;
}

function cleanAnimalName(raw: string): string {
  const cleaned = decodeHtmlEntities(raw).replace(/\s+/g, ' ').trim();
  if (!cleaned) return '';
  return cleaned.slice(0, 40);
}

function padAnimalNumber(rawDigits: string): string {
  const t = rawDigits.trim();
  if (t === '0' || t === '00') return t;
  if (/^\d{3}$/.test(t)) return t;
  const n = Number.parseInt(t, 10);
  if (Number.isNaN(n)) return t;
  if (n === 0) return '0';
  return n < 10 ? `0${n}` : String(n);
}

function normalizeJokerOrNumber(rawNum: string, rawAnimal = ''): string | null {
  const numNorm = normalizeLookupKey(rawNum).toUpperCase().replace(/\s+/g, '');
  const animNorm = normalizeLookupKey(rawAnimal).toUpperCase();

  if (numNorm === 'A' || numNorm === '0A' || numNorm === 'COMODINA') return 'A';
  if (numNorm === 'B' || numNorm === '0B' || numNorm === 'COMODINB') return 'B';

  if (!numNorm || !/^\d{1,3}$/.test(numNorm)) {
    if (animNorm.includes('COMODIN A') || animNorm.includes('LEONCITO')) return 'A';
    if (animNorm.includes('COMODIN B')) return 'B';
    return null;
  }

  return padAnimalNumber(numNorm);
}

function parseAnimalValueText(valText: string): {winningNumber: string; animalName: string} | null {
  const cleaned = decodeHtmlEntities(valText).replace(/\s+/g, ' ').trim();
  if (!cleaned || /^[-–]+$/.test(cleaned)) return null;

  const jokerPrefix = cleaned.match(/^(?:0?([AB]))(?:\s*[-–:.]?\s*(.*))?$/i);
  if (jokerPrefix) {
    const code = jokerPrefix[1].toUpperCase();
    const fallbackName = code === 'A' ? 'Comodín A (Leoncito)' : 'Comodín B (Selva Plus)';
    return {
      winningNumber: code,
      animalName: cleanAnimalName(jokerPrefix[2] || '') || fallbackName,
    };
  }

  const comodinMatch = cleaned.match(/^Comod[ií]n\s*([AB])(?:\s*[-–:.]?\s*(.*))?$/i);
  if (comodinMatch) {
    const code = comodinMatch[1].toUpperCase();
    const fallbackName = code === 'A' ? 'Comodín A (Leoncito)' : 'Comodín B (Selva Plus)';
    return {
      winningNumber: code,
      animalName: cleanAnimalName(comodinMatch[2] || cleaned) || fallbackName,
    };
  }

  if (/^leoncito$/i.test(cleaned)) {
    return {winningNumber: 'A', animalName: 'Comodín A (Leoncito)'};
  }

  const numMatch = cleaned.match(/^(\d{1,3})(?:\s+(.*))?$/);
  if (!numMatch) return null;

  return {
    winningNumber: padAnimalNumber(numMatch[1]),
    animalName: cleanAnimalName(numMatch[2] || ''),
  };
}

export function parseLoteriaDeHoyHtml(
  rawBody: string,
  category: SourceCategoryHint,
  drawDate: string,
  mapping?: Record<string, string>
): ExtractedDrawItem[] {
  const results: ExtractedDrawItem[] = [];
  const seen = new Set<string>();

  // 1) Formato Animalitos (<div class="title-center"> + <h3> + <div class="circle-legend"><h4>num animal</h4><h5>hora</h5></div>)
  if (rawBody.includes('title-center')) {
    const blocks = rawBody.split(/<div[^>]*class="[^"]*title-center[^"]*"[^>]*>/i).slice(1);
    for (const block of blocks) {
      const h3Match = block.match(/<h3[^>]*>([\s\S]*?)<\/h3>/i);
      if (!h3Match) continue;
      const title = stripHtmlTags(h3Match[1]);
      const resolved = resolveExternalProductCode(title, 'animalitos', mapping);
      if (!resolved) continue;

      const blockHeader = block.split(/<div[^>]*class="[^"]*js-con/i)[0] || block.slice(0, 600);
      const blockDate = parseSpanishDateISO(stripHtmlTags(blockHeader)) || drawDate;

      const bodySection = block.split(/<\/section>|<\/table>|<div[^>]*class="[^"]*title-center/i)[0] || block;
      const legendRegex = /<div[^>]*class="[^"]*circle-legend[^"]*"[^>]*>([\s\S]*?)<\/div>/gi;
      let legendM: RegExpExecArray | null;
      let foundLegends = 0;

      while ((legendM = legendRegex.exec(bodySection)) !== null) {
        foundLegends += 1;
        const inner = legendM[1];
        const h4M = inner.match(/<h4[^>]*>([\s\S]*?)<\/h4>/i);
        const h5M = inner.match(/<h5[^>]*>([\s\S]*?)<\/h5>/i);
        if (!h4M || !h5M) continue;

        const timeStr = stripHtmlTags(h5M[1]);
        const drawTime = normalizeTimeTo24h(timeStr);
        const valText = stripHtmlTags(h4M[1]);
        if (!drawTime) continue;

        const parsedVal = parseAnimalValueText(valText);
        if (!parsedVal) continue;

        const key = `${resolved.productCode}|${blockDate}|${drawTime}`;
        if (seen.has(key)) continue;
        seen.add(key);

        results.push({
          external_key: resolved.externalKey,
          product_code: resolved.productCode,
          draw_date: blockDate,
          draw_time: drawTime,
          winning_number: parsedVal.winningNumber,
          animal_name: parsedVal.animalName || undefined,
          source_name: 'Lotería de Hoy',
          raw_snippet: `${title}: ${timeStr} -> ${valText}`.slice(0, 80),
        });
      }

      // Respaldo por si un bloque no tiene contenedor circle-legend (soporta ambos órdenes h4/h5)
      if (foundLegends === 0) {
        const pairRegex =
          /(?:<h4[^>]*>([\s\S]*?)<\/h4>[\s\S]{0,140}?<h5[^>]*>([\s\S]*?)<\/h5>|<h5[^>]*>([\s\S]*?)<\/h5>[\s\S]{0,140}?<h4[^>]*>([\s\S]*?)<\/h4>)/gi;
        let m: RegExpExecArray | null;
        while ((m = pairRegex.exec(bodySection)) !== null) {
          const rawVal = m[1] ?? m[4] ?? '';
          const rawTime = m[2] ?? m[3] ?? '';
          const timeStr = stripHtmlTags(rawTime);
          const drawTime = normalizeTimeTo24h(timeStr);
          const valText = stripHtmlTags(rawVal);
          if (!drawTime) continue;

          const parsedVal = parseAnimalValueText(valText);
          if (!parsedVal) continue;

          const key = `${resolved.productCode}|${blockDate}|${drawTime}`;
          if (seen.has(key)) continue;
          seen.add(key);

          results.push({
            external_key: resolved.externalKey,
            product_code: resolved.productCode,
            draw_date: blockDate,
            draw_time: drawTime,
            winning_number: parsedVal.winningNumber,
            animal_name: parsedVal.animalName || undefined,
            source_name: 'Lotería de Hoy',
            raw_snippet: `${title}: ${timeStr} -> ${valText}`.slice(0, 80),
          });
        }
      }
    }
  }

  // 2) Formato Loterías y Terminales (<table class="resultados">)
  const tableRegex = /<table[^>]*class="[^"]*resultados[^"]*"[^>]*>([\s\S]*?)<\/table>/gi;
  let tblMatch: RegExpExecArray | null;
  while ((tblMatch = tableRegex.exec(rawBody)) !== null) {
    const tblHtml = tblMatch[1];
    const thMatch = tblHtml.match(/<th[^>]*>([\s\S]*?)<\/th>/i);
    if (!thMatch) continue;
    const title = stripHtmlTags(thMatch[1]);
    const resolved = resolveExternalProductCode(
      title,
      category === 'mixed' ? 'loterias' : category,
      mapping
    );
    if (!resolved) continue;

    const tbodyMatch = tblHtml.match(/<tbody[^>]*>([\s\S]*?)<\/tbody>/i);
    const bodyHtml = tbodyMatch ? tbodyMatch[1] : tblHtml;
    const rows: string[][] = [];
    const trRegex = /<tr[^>]*>([\s\S]*?)<\/tr>/gi;
    let trM: RegExpExecArray | null;
    while ((trM = trRegex.exec(bodyHtml)) !== null) {
      const cells: string[] = [];
      const tdRegex = /<t[dh][^>]*>([\s\S]*?)<\/t[dh]>/gi;
      let tdM: RegExpExecArray | null;
      while ((tdM = tdRegex.exec(trM[1])) !== null) {
        cells.push(stripHtmlTags(tdM[1]));
      }
      if (cells.length >= 2) rows.push(cells);
    }
    if (rows.length === 0) continue;

    // Detectar tabla horizontal (Terminales: fila 1 = Horario + horas, fila 2 = Resultados + números)
    const firstRowNorm = normalizeLookupKey(rows[0][0] || '');
    if (rows.length >= 2 && (firstRowNorm.includes('horario') || firstRowNorm.includes('hora'))) {
      const timesRow = rows[0];
      const valuesRow = rows[1];
      const maxCols = Math.min(timesRow.length, valuesRow.length);
      for (let c = 1; c < maxCols; c++) {
        const drawTime = normalizeTimeTo24h(timesRow[c]);
        const valClean = (valuesRow[c] || '').replace(/\D+/g, '');
        if (!drawTime || !/^\d{1,3}$/.test(valClean)) continue;
        const key = `${resolved.productCode}|${drawDate}|${drawTime}`;
        if (seen.has(key)) continue;
        seen.add(key);

        results.push({
          external_key: resolved.externalKey,
          product_code: resolved.productCode,
          draw_date: drawDate,
          draw_time: drawTime,
          winning_number: valClean.padStart(2, '0'),
          source_name: 'Lotería de Hoy',
          raw_snippet: `${title}: ${timesRow[c]} -> ${valClean}`.slice(0, 80),
        });
      }
      continue;
    }

    // Tabla vertical estándar de Triples: col 0 = hora, col 1 = primer triple (3 dígitos)
    for (const cells of rows) {
      const drawTime = normalizeTimeTo24h(cells[0]);
      if (!drawTime) continue;
      let winNum = '';
      for (let c = 1; c < cells.length; c++) {
        const match3 = cells[c].match(/\b(\d{3})\b/);
        if (match3) {
          winNum = match3[1];
          break;
        }
        const match2 = cells[c].match(/\b(\d{2})\b/);
        if (match2 && c === 1) {
          winNum = match2[1];
          break;
        }
      }
      if (!winNum) continue;
      const key = `${resolved.productCode}|${drawDate}|${drawTime}`;
      if (seen.has(key)) continue;
      seen.add(key);

      results.push({
        external_key: resolved.externalKey,
        product_code: resolved.productCode,
        draw_date: drawDate,
        draw_time: drawTime,
        winning_number: winNum,
        source_name: 'Lotería de Hoy',
        raw_snippet: `${title}: ${cells[0]} -> ${winNum}`.slice(0, 80),
      });
    }
  }

  return results;
}

export function parseTuAzarHtml(
  rawBody: string,
  category: SourceCategoryHint,
  drawDate: string,
  mapping?: Record<string, string>
): ExtractedDrawItem[] {
  const results: ExtractedDrawItem[] = [];
  const seen = new Set<string>();
  const cards = rawBody.split(/<div[^>]*class="[^"]*lc-card[^"]*"[^>]*>/i).slice(1);

  for (const card of cards) {
    const titleMatch = card.match(/<h3[^>]*class="[^"]*lc-title[^"]*"[^>]*>([\s\S]*?)<\/h3>/i);
    if (!titleMatch) continue;
    const title = stripHtmlTags(titleMatch[1]);

    const resolved = resolveExternalProductCode(
      title,
      category === 'mixed'
        ? card.includes('lc-tile-animal')
          ? 'animalitos'
          : 'loterias'
        : category,
      mapping
    );
    if (!resolved) continue;

    // 1) Formato Animalitos (.lc-tile — usar tokens de clase exactos para no cortar en lc-tiles / lc-tile-time / lc-tile-label)
    const tileTagRegex = /<div[^>]*class="([^"]*)"[^>]*>/gi;
    const tileStarts: {index: number; empty: boolean}[] = [];
    let tileTagM: RegExpExecArray | null;
    while ((tileTagM = tileTagRegex.exec(card)) !== null) {
      const tokens = tileTagM[1].trim().split(/\s+/);
      if (!tokens.includes('lc-tile')) continue;
      tileStarts.push({index: tileTagM.index, empty: tokens.includes('lc-tile--empty')});
    }

    if (tileStarts.length > 0) {
      for (let i = 0; i < tileStarts.length; i++) {
        if (tileStarts[i].empty) continue;
        const start = tileStarts[i].index;
        const end = i + 1 < tileStarts.length ? tileStarts[i + 1].index : card.length;
        const tile = card.slice(start, end);

        const timeM = tile.match(/class="[^"]*lc-tile-time[^"]*"[^>]*>([\s\S]*?)<\/[^>]+>/i);
        const numM = tile.match(/class="[^"]*lc-tile-num[^"]*"[^>]*>([\s\S]*?)<\/[^>]+>/i);
        const animalM = tile.match(/class="[^"]*lc-tile-animal[^"]*"[^>]*>([\s\S]*?)<\/[^>]+>/i);
        if (!timeM || !numM) continue;
        const drawTime = normalizeTimeTo24h(stripHtmlTags(timeM[1]));
        const rawNumToken = stripHtmlTags(numM[1]).trim();
        const animalName = animalM ? cleanAnimalName(stripHtmlTags(animalM[1])) : '';
        const winNum = normalizeJokerOrNumber(rawNumToken, animalName);
        if (!drawTime || !winNum) continue;

        const key = `${resolved.productCode}|${drawDate}|${drawTime}`;
        if (seen.has(key)) continue;
        seen.add(key);

        results.push({
          external_key: resolved.externalKey,
          product_code: resolved.productCode,
          draw_date: drawDate,
          draw_time: drawTime,
          winning_number: winNum,
          animal_name: animalName || undefined,
          source_name: 'TuAzar',
          raw_snippet: `${title}: ${stripHtmlTags(timeM[1])} -> ${winNum} ${animalName}`.slice(0, 80),
        });
      }
      continue;
    }

    // 2) Formato Loterías (.lc-table / .lc-row)
    const rows = card.split(/<div[^>]*class="[^"]*lc-row(?![^"]*lc-row--head)[^"]*"[^>]*>/i).slice(1);
    for (const rowHtml of rows) {
      const timeM = rowHtml.match(/class="[^"]*lc-cell--time[^"]*"[^>]*>([\s\S]*?)<\/[^>]+>/i);
      if (!timeM) continue;
      const drawTime = normalizeTimeTo24h(stripHtmlTags(timeM[1]));
      if (!drawTime) continue;

      const cellRegex = /<div[^>]*class="[^"]*lc-cell(?![^"]*lc-cell--time)[^"]*"[^>]*>([\s\S]*?)<\/div>/gi;
      let cellM: RegExpExecArray | null;
      let winNum = '';
      while ((cellM = cellRegex.exec(rowHtml)) !== null) {
        const txt = stripHtmlTags(cellM[1]);
        const tripleM = txt.match(/\b(\d{3})\b/);
        if (tripleM) {
          winNum = tripleM[1];
          break;
        }
      }
      if (!winNum) continue;
      const key = `${resolved.productCode}|${drawDate}|${drawTime}`;
      if (seen.has(key)) continue;
      seen.add(key);

      results.push({
        external_key: resolved.externalKey,
        product_code: resolved.productCode,
        draw_date: drawDate,
        draw_time: drawTime,
        winning_number: winNum,
        source_name: 'TuAzar',
        raw_snippet: `${title}: ${stripHtmlTags(timeM[1])} -> ${winNum}`.slice(0, 80),
      });
    }
  }

  return results;
}

export function parseExternalProviderPayload(params: {
  rawBody: string;
  contentType: string;
  mapping?: Record<string, string>;
  fallbackDate: string;
  endpointUrl?: string;
  tipo?: ApiProviderType;
}): ExtractedDrawItem[] {
  const {rawBody, contentType, mapping, fallbackDate, endpointUrl = '', tipo} = params;
  const trimmed = rawBody.trim();
  const lowerUrl = endpointUrl.toLowerCase();

  // 1) JSON API payload (incluye Lotterly para El Guacharito Millonario)
  if (contentType.includes('application/json') || trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      const parsed = JSON.parse(rawBody) as unknown;
      const results: ExtractedDrawItem[] = [];
      const list: unknown[] = Array.isArray(parsed)
        ? parsed
        : Array.isArray((parsed as {results?: unknown[]})?.results)
        ? (parsed as {results: unknown[]}).results
        : Array.isArray((parsed as {data?: unknown[]})?.data)
        ? (parsed as {data: unknown[]}).data
        : [];

      const isGuacharitoLotterly =
        lowerUrl.includes('el-guacharito-millonario') || lowerUrl.includes('elguacharitomillonario');

      for (const item of list) {
        if (!item || typeof item !== 'object') continue;
        const rec = item as Record<string, unknown>;
        const rawGame = String(
          rec.product_code ?? rec.game ?? rec.lottery ?? rec.loteria ?? rec.producto ?? rec.name ?? ''
        );
        const resolved = rawGame.trim()
          ? resolveExternalProductCode(rawGame, 'mixed', mapping)
          : isGuacharitoLotterly
          ? {productCode: 'GU', externalKey: 'El Guacharito Millonario'}
          : null;
        const rawTime = String(rec.draw_time ?? rec.time ?? rec.hora ?? rec.sorteo ?? '');
        const drawTime = normalizeTimeTo24h(rawTime);
        const rawNum = String(
          rec.winning_number ?? rec.number ?? rec.numero ?? rec.result ?? rec.resultado ?? ''
        ).trim();
        const rawDate = String(rec.draw_date ?? rec.date ?? rec.fecha ?? fallbackDate).slice(0, 10);
        const rawAnimal = cleanAnimalName(String(rec.animal ?? rec.animal_name ?? rec.nombre ?? ''));
        const normWin = normalizeJokerOrNumber(rawNum, rawAnimal);
        if (resolved && drawTime && normWin) {
          results.push({
            external_key: resolved.externalKey,
            product_code: resolved.productCode,
            draw_date: /^\d{4}-\d{2}-\d{2}$/.test(rawDate) ? rawDate : fallbackDate,
            draw_time: drawTime,
            winning_number: normWin,
            animal_name: rawAnimal || undefined,
            source_name: isGuacharitoLotterly ? 'El Guacharito Oficial' : 'JSON API',
          });
        }
      }
      return results;
    } catch {
      // Fallback a parser HTML si no es JSON válido
    }
  }

  const category = inferCategoryHint(endpointUrl, rawBody, tipo);
  const detectedDate = detectHtmlDateISO(rawBody, fallbackDate);

  // 2) Portal oficial Selva Plus (selvaplus.com)
  if (lowerUrl.includes('selvaplus.com')) {
    return parseSelvaPlusHtml(rawBody, detectedDate || fallbackDate);
  }

  // 2.1) Portal oficial El Guacharito Millonario (si devuelve HTML renderizado)
  if (lowerUrl.includes('elguacharitomillonario.com')) {
    return parseGuacharitoHtml(rawBody, detectedDate || fallbackDate);
  }

  // 3) Lotería de Hoy (HTML estructurado)
  if (
    tipo === 'loteriadehoy' ||
    lowerUrl.includes('loteriadehoy.com') ||
    rawBody.includes('title-center') ||
    rawBody.includes('class="resultados"')
  ) {
    return parseLoteriaDeHoyHtml(rawBody, category, detectedDate || fallbackDate, mapping);
  }

  // 4) TuAzar (HTML estructurado .lc-card)
  if (
    tipo === 'tuazar' ||
    lowerUrl.includes('tuazar.com') ||
    rawBody.includes('lc-card')
  ) {
    return parseTuAzarHtml(rawBody, category, detectedDate || fallbackDate, mapping);
  }

  // 5) Fallback genérico por texto plano (solo para páginas personalizadas no estructuradas)
  const results: ExtractedDrawItem[] = [];
  const plain = stripHtmlTags(rawBody);
  const normPlain = normalizeLookupKey(plain);
  const customEntries = Object.entries(mapping || {}).filter(
    ([ext, code]) => ext.trim().length > 0 && String(code).trim().length > 0
  );
  if (customEntries.length === 0) return results;

  for (const [extKey, prodCode] of customEntries) {
    const idx = normPlain.indexOf(normalizeLookupKey(extKey));
    if (idx === -1) continue;
    const windowSlice = normPlain.slice(idx, idx + 800);
    const pairRegex =
      /(\d{1,2}\s+\d{2}\s*(?:am|pm)?)\s+(0?[ab]|\d{1,3})\b/gi;
    let m: RegExpExecArray | null;
    while ((m = pairRegex.exec(windowSlice)) !== null) {
      const timeCandidate = m[1].replace(/^(\d{1,2})\s+(\d{2})/, '$1:$2');
      const drawTime = normalizeTimeTo24h(timeCandidate);
      const winNum = normalizeJokerOrNumber(m[2].trim());
      if (drawTime && winNum) {
        results.push({
          external_key: extKey,
          product_code: String(prodCode).trim().toUpperCase(),
          draw_date: detectedDate || fallbackDate,
          draw_time: drawTime,
          winning_number: winNum,
          raw_snippet: m[0].slice(0, 60),
        });
      }
    }
  }

  return results;
}

export function parseSelvaPlusHtml(rawBody: string, drawDate: string): ExtractedDrawItem[] {
  const results: ExtractedDrawItem[] = [];
  const seen = new Set<string>();
  const plain = stripHtmlTags(rawBody);
  const slotRegex =
    /\b((?:0?[89]|1[0-9]|20):15\s*(?:AM|PM)?)\b[\s\-–:|•]{0,20}(?:(?:Comod[ií]n\s*([AB]))|(0?[AB]|\d{1,2}))\b(?:\s+([A-Za-zÁÉÍÓÚáéíóúÑñüÜ() ]{2,28}))?/gi;

  let m: RegExpExecArray | null;
  while ((m = slotRegex.exec(plain)) !== null) {
    const drawTime = normalizeTimeTo24h(m[1]);
    if (!drawTime) continue;
    const rawNum = m[2] ? m[2] : m[3] || '';
    const animalHint = cleanAnimalName(m[4] || '');
    const winNum = normalizeJokerOrNumber(rawNum, animalHint);
    if (!winNum) continue;
    const key = `SP|${drawDate}|${drawTime}`;
    if (seen.has(key)) continue;
    seen.add(key);

    results.push({
      external_key: 'Selva Plus',
      product_code: 'SP',
      draw_date: drawDate,
      draw_time: drawTime,
      winning_number: winNum,
      animal_name:
        winNum === 'A'
          ? 'Comodín A (Leoncito)'
          : winNum === 'B'
          ? 'Comodín B (Selva Plus)'
          : animalHint || undefined,
      source_name: 'Selva Plus Oficial',
      raw_snippet: m[0].slice(0, 80),
    });
  }

  return results;
}

export function parseGuacharitoHtml(rawBody: string, drawDate: string): ExtractedDrawItem[] {
  const results: ExtractedDrawItem[] = [];
  const seen = new Set<string>();
  const plain = stripHtmlTags(rawBody);
  const slotRegex =
    /\b((?:0?[89]|1[0-9]|2[0-3]):(?:00|15|30|45)\s*(?:AM|PM)?)\b[\s\-–:|•]{0,20}(0?[AB]|\d{1,2})\b(?:\s+([A-Za-zÁÉÍÓÚáéíóúÑñüÜ() ]{2,28}))?/gi;

  let m: RegExpExecArray | null;
  while ((m = slotRegex.exec(plain)) !== null) {
    const drawTime = normalizeTimeTo24h(m[1]);
    if (!drawTime) continue;
    const rawNum = m[2] || '';
    const animalHint = cleanAnimalName(m[3] || '');
    const winNum = normalizeJokerOrNumber(rawNum, animalHint);
    if (!winNum) continue;
    const key = `GU|${drawDate}|${drawTime}`;
    if (seen.has(key)) continue;
    seen.add(key);

    results.push({
      external_key: 'El Guacharito',
      product_code: 'GU',
      draw_date: drawDate,
      draw_time: drawTime,
      winning_number: winNum,
      animal_name: animalHint || undefined,
      source_name: 'Guacharito Millonario Oficial',
      raw_snippet: m[0].slice(0, 80),
    });
  }

  return results;
}

function normalizeComparableNumber(raw: string): string {
  const trimmed = raw.trim();
  const joker = normalizeJokerOrNumber(trimmed);
  if (joker === 'A' || joker === 'B') return joker;
  if (trimmed === '0' || trimmed === '00') return trimmed;
  if (/^\d{3}$/.test(trimmed)) return trimmed;
  const n = Number.parseInt(trimmed, 10);
  if (Number.isNaN(n)) return trimmed.toUpperCase();
  return n < 10 ? `0${n}` : String(n);
}

export function reconcileExtractedDraws(
  primaryItems: ExtractedDrawItem[],
  secondaryItems: ExtractedDrawItem[]
): ExtractedDrawItem[] {
  const primaryMap = new Map<string, ExtractedDrawItem>();
  const secondaryMap = new Map<string, ExtractedDrawItem>();

  for (const item of primaryItems) {
    const key = `${item.product_code.toUpperCase()}|${item.draw_date}|${item.draw_time}`;
    if (!primaryMap.has(key)) primaryMap.set(key, item);
  }
  for (const item of secondaryItems) {
    const key = `${item.product_code.toUpperCase()}|${item.draw_date}|${item.draw_time}`;
    if (!secondaryMap.has(key)) secondaryMap.set(key, item);
  }

  const merged: ExtractedDrawItem[] = [];
  const allKeys = new Set<string>([...primaryMap.keys(), ...secondaryMap.keys()]);

  for (const key of allKeys) {
    const pri = primaryMap.get(key);
    const sec = secondaryMap.get(key);
    if (pri && sec) {
      const same =
        normalizeComparableNumber(pri.winning_number) ===
        normalizeComparableNumber(sec.winning_number);
      const state: ConciliacionEstado = same ? 'coincide' : 'discrepancia';
      merged.push({
        ...pri,
        animal_name: pri.animal_name || sec.animal_name,
        conciliacion_estado: state,
        fuente_secundaria: sec.source_name || 'TuAzar',
        numero_secundario: sec.winning_number,
      });
    } else if (pri) {
      merged.push({
        ...pri,
        conciliacion_estado: 'unico',
        fuente_secundaria: pri.source_name || 'Lotería de Hoy',
      });
    } else if (sec) {
      merged.push({
        ...sec,
        conciliacion_estado: 'unico',
        fuente_secundaria: `${sec.source_name || 'TuAzar'} (Respaldo)`,
      });
    }
  }

  return merged.sort((a, b) => {
    if (a.draw_date !== b.draw_date) return b.draw_date.localeCompare(a.draw_date);
    if (a.draw_time !== b.draw_time) return b.draw_time.localeCompare(a.draw_time);
    return a.product_code.localeCompare(b.product_code);
  });
}

export async function fetchExternalDrawSource(params: {
  endpoint_url: string;
  tipo?: ApiProviderType;
  api_token?: string;
  mapeo_productos_json?: Record<string, string>;
  target_date?: string;
  timeoutMs?: number;
}): Promise<{extracted: ExtractedDrawItem[]; detectedDate: string}> {
  const initialSafeUrl = validateOutboundHttpUrl(params.endpoint_url);
  const caracasToday = getCaracasTodayISO();
  const targetDate =
    params.target_date && /^\d{4}-\d{2}-\d{2}$/.test(params.target_date)
      ? params.target_date
      : caracasToday;

  // Nunca extraer ni inventar sorteos de fechas futuras respecto a Caracas
  if (targetDate > caracasToday) {
    return {extracted: [], detectedDate: targetDate};
  }

  let effectiveUrl = initialSafeUrl;
  const hostLower = initialSafeUrl.hostname.toLowerCase();
  if (hostLower.includes('elguacharitomillonario.com') || hostLower.includes('api.lotterly.co')) {
    effectiveUrl = validateOutboundHttpUrl(
      `https://api.lotterly.co/v1/results/el-guacharito-millonario/?exact_date=${encodeURIComponent(targetDate)}`
    );
  }

  const isLoteriaDeHoy =
    params.tipo === 'loteriadehoy' || effectiveUrl.hostname.toLowerCase().includes('loteriadehoy.com');
  const isTuAzar =
    params.tipo === 'tuazar' || effectiveUrl.hostname.toLowerCase().includes('tuazar.com');

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), params.timeoutMs ?? 12000);
  try {
    const headers: Record<string, string> = {
      Accept: 'application/json, text/html, */*',
      'User-Agent': 'MHplay-ResultSync/2.1',
      'Cache-Control': 'no-cache, no-store, max-age=0',
      Pragma: 'no-cache',
    };
    if (params.api_token && params.api_token.trim()) {
      headers.Authorization = `Bearer ${params.api_token.trim()}`;
      headers['X-API-Key'] = params.api_token.trim();
    }

    let method: 'GET' | 'POST' = 'GET';
    let body: string | undefined;
    if (isLoteriaDeHoy && targetDate !== caracasToday) {
      method = 'POST';
      headers['Content-Type'] = 'application/x-www-form-urlencoded';
      body = `fecha=${encodeURIComponent(targetDate)}`;
    }

    // TuAzar (Cloudflare) ignora Cache-Control: no-cache y devuelve cf-cache-status: HIT;
    // un query param dinámico en GET fuerza cf-cache-status: MISS y HTML fresco del origen.
    const requestUrl = new URL(effectiveUrl.toString());
    if (method === 'GET' && (isTuAzar || isLoteriaDeHoy)) {
      requestUrl.searchParams.set('_ts', String(Date.now()));
    }

    const resp = await fetch(requestUrl.toString(), {
      method,
      headers,
      body,
      signal: controller.signal,
    });
    if (!resp.ok) {
      throw new Error(`El proveedor (${effectiveUrl.hostname}) respondió HTTP ${resp.status}.`);
    }
    const text = await resp.text();
    const contentType = resp.headers.get('content-type') || '';
    const detectedDate = detectHtmlDateISO(text, targetDate);

    // TuAzar sólo expone el día más reciente en sus páginas estándar: si se pide un backfill
    // de otra fecha y la página corresponde a hoy, no mezclar fechas equivocadas.
    if (isTuAzar && targetDate !== caracasToday && detectedDate !== targetDate) {
      return {extracted: [], detectedDate};
    }

    let extracted = parseExternalProviderPayload({
      rawBody: text,
      contentType,
      mapping: params.mapeo_productos_json,
      fallbackDate: targetDate,
      endpointUrl: effectiveUrl.toString(),
      tipo: params.tipo,
    });

    // Conservar estrictamente la fecha solicitada
    extracted = extracted.filter((item) => item.draw_date === targetDate);

    // En el día en curso, nunca aceptar horas que aún no se han sorteado en Caracas
    if (targetDate === caracasToday) {
      const currentTime = getCaracasCurrentTime();
      extracted = extracted.filter((item) => item.draw_time <= currentTime);
    }

    return {extracted, detectedDate};
  } finally {
    clearTimeout(timer);
  }
}

export const DEFAULT_DUAL_SYNC_ENDPOINTS: {
  primary: {url: string; tipo: ApiProviderType; label: string}[];
  secondary: {url: string; tipo: ApiProviderType; label: string}[];
} = {
  primary: [
    {
      url: 'https://loteriadehoy.com/animalitos/resultados/',
      tipo: 'loteriadehoy',
      label: 'Lotería de Hoy (Animalitos)',
    },
    {
      url: 'https://loteriadehoy.com/loterias/resultados/',
      tipo: 'loteriadehoy',
      label: 'Lotería de Hoy (Loterías)',
    },
    {
      url: 'https://api.lotterly.co/v1/results/el-guacharito-millonario/',
      tipo: 'custom_json',
      label: 'El Guacharito Millonario Oficial',
    },
  ],
  secondary: [
    {
      url: 'https://resultados.tuazar.com/loteria/animalitos/resultados/',
      tipo: 'tuazar',
      label: 'TuAzar (Animalitos)',
    },
    {
      url: 'https://resultados.tuazar.com/loteria/resultados/',
      tipo: 'tuazar',
      label: 'TuAzar (Loterías)',
    },
  ],
};
