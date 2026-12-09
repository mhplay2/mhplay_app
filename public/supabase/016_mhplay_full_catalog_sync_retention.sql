-- ============================================================================
-- MHplay — Migración 016: Catálogo Completo (Animalitos / Triples / Terminales),
-- Sincronización Dual Lotería de Hoy ↔ TuAzar y Retención Histórica >= 15 Días
-- ============================================================================
-- Incluye:
--   1) Trazabilidad de conciliación cruzada (conciliacion_estado, fuente_secundaria,
--      numero_secundario) e índices compuestos permanentes (>= 15 días, sin purga).
--   2) Actualización de conjuntos dinámicos (standard_38, mega_40, extended_77, centena_100)
--      y carga completa de todos los productos de loteriadehoy.com y resultados.tuazar.com.
--   3) Soporte de productos mega_40 / centena_100 en mhplay_create_product y nombre
--      oficial de animalito en mhplay_master_publish_or_edit_draw con protección manual.
--   4) Consultas por rango de fechas (p_from / p_to) en mhplay_get_draws,
--      mhplay_master_get_sorteo_results y mhplay_get_tickets (sin truncamiento).
--   5) Seed idempotente de fuentes principales y de respaldo en api_providers.
-- ============================================================================

-- 1. Columnas de conciliación cruzada e índices permanentes de retención (>= 15 días)
DO $$
BEGIN
  ALTER TABLE public.sorteo_results
    ADD COLUMN IF NOT EXISTS conciliacion_estado TEXT NOT NULL DEFAULT 'unico',
    ADD COLUMN IF NOT EXISTS fuente_secundaria TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS numero_secundario TEXT DEFAULT NULL;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.sorteo_results'::regclass
      AND conname = 'sorteo_results_conciliacion_estado_check'
  ) THEN
    ALTER TABLE public.sorteo_results
      ADD CONSTRAINT sorteo_results_conciliacion_estado_check
      CHECK (conciliacion_estado IN ('unico', 'coincide', 'discrepancia', 'manual'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_resultados_sorteos_fecha_prod
  ON public.resultados_sorteos (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_sorteo_results_fecha_prod
  ON public.sorteo_results (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_apuestas_fecha_prod_hora
  ON public.apuestas (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_tickets_created_estado
  ON public.tickets (created_at DESC, estado);

-- Garantía explícita en catálogo de tipos de juego
UPDATE public.tipos_juego
SET
  descripcion = 'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–40 / 01–75 / 01–99).',
  updated_at = NOW()
WHERE codigo = 'ANIMALITOS';

-- 2. Catálogo completo dinámico de Productos (Animalitos, Triples, Terminales y Tripletas)
DO $$
DECLARE
  v_anim_id BIGINT;
  v_trip_id BIGINT;
  v_term_id BIGINT;
  v_tripleta_id BIGINT;
  v_std_38 JSONB;
  v_mega_40 JSONB;
  v_ext_77 JSONB;
  v_cent_100 JSONB;
  v_selva_103 JSONB;
  v_h_8_19 JSONB := '["08:00","09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb;
  v_h_9_19 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb;
  v_h_9_20 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00","20:00"]'::jsonb;
  v_h_9_21 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00","20:00","21:00"]'::jsonb;
  v_h_8_18 JSONB := '["08:00","09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb;
  v_h_9_18 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb;
  v_h_805_1905 JSONB := '["08:05","09:05","10:05","11:05","12:05","13:05","14:05","15:05","16:05","17:05","18:05","19:05"]'::jsonb;
  v_h_805_1805 JSONB := '["08:05","09:05","10:05","11:05","12:05","13:05","14:05","15:05","16:05","17:05","18:05"]'::jsonb;
  v_h_810_1910 JSONB := '["08:10","09:10","10:10","11:10","12:10","13:10","14:10","15:10","16:10","17:10","18:10","19:10"]'::jsonb;
  v_h_910_1910 JSONB := '["09:10","10:10","11:10","12:10","13:10","14:10","15:10","16:10","17:10","18:10","19:10"]'::jsonb;
  v_h_815_1915 JSONB := '["08:15","09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15","19:15"]'::jsonb;
  v_h_815_2015 JSONB := '["08:15","09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15","19:15","20:15"]'::jsonb;
  v_h_915_1815 JSONB := '["09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15"]'::jsonb;
  v_h_830_1930 JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30"]'::jsonb;
  v_h_830_2030 JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30","20:30"]'::jsonb;
  v_h_930_1830 JSONB := '["09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30"]'::jsonb;
  v_h_930_2030 JSONB := '["09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30","20:30"]'::jsonb;
  v_h_940_1940 JSONB := '["09:40","10:40","11:40","12:40","13:40","14:40","15:40","16:40","17:40","18:40","19:40"]'::jsonb;
  v_h_855_1955 JSONB := '["08:55","09:55","10:55","11:55","12:55","13:55","14:55","15:55","16:55","17:55","18:55","19:55"]'::jsonb;
BEGIN
  SELECT id INTO v_anim_id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
  SELECT id INTO v_trip_id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
  SELECT id INTO v_term_id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
  SELECT id INTO v_tripleta_id FROM public.tipos_juego WHERE codigo = 'TRIPLETAS' LIMIT 1;

  v_std_38 := '[
    {"number":"0","name":"Delfín"},{"number":"00","name":"Ballena"},
    {"number":"01","name":"Carnero"},{"number":"02","name":"Toro"},{"number":"03","name":"Ciempiés"},
    {"number":"04","name":"Alacrán"},{"number":"05","name":"León"},{"number":"06","name":"Rana"},
    {"number":"07","name":"Perico"},{"number":"08","name":"Ratón"},{"number":"09","name":"Águila"},
    {"number":"10","name":"Tigre"},{"number":"11","name":"Gato"},{"number":"12","name":"Caballo"},
    {"number":"13","name":"Mono"},{"number":"14","name":"Paloma"},{"number":"15","name":"Zorro"},
    {"number":"16","name":"Oso"},{"number":"17","name":"Pavo"},{"number":"18","name":"Burro"},
    {"number":"19","name":"Chivo"},{"number":"20","name":"Cochino"},{"number":"21","name":"Gallo"},
    {"number":"22","name":"Camello"},{"number":"23","name":"Cebra"},{"number":"24","name":"Iguana"},
    {"number":"25","name":"Gallina"},{"number":"26","name":"Vaca"},{"number":"27","name":"Perro"},
    {"number":"28","name":"Zamuro"},{"number":"29","name":"Elefante"},{"number":"30","name":"Caimán"},
    {"number":"31","name":"Lapa"},{"number":"32","name":"Ardilla"},{"number":"33","name":"Pescado"},
    {"number":"34","name":"Venado"},{"number":"35","name":"Jirafa"},{"number":"36","name":"Culebra"}
  ]'::jsonb;

  v_mega_40 := v_std_38 || '[
    {"number":"37","name":"Hormiga"},{"number":"38","name":"Búho"},
    {"number":"39","name":"Conejo"},{"number":"40","name":"Avispa"}
  ]'::jsonb;

  v_ext_77 := v_std_38 || '[
    {"number":"37","name":"Hormiga"},{"number":"38","name":"Escorpión"},{"number":"39","name":"Conejo"},
    {"number":"40","name":"Avispa"},{"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},
    {"number":"43","name":"Mariposa"},{"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},
    {"number":"46","name":"Puma"},{"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},
    {"number":"49","name":"Pereza"},{"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},
    {"number":"52","name":"Pulpo"},{"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},
    {"number":"55","name":"Oso Hormiguero"},{"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},
    {"number":"58","name":"Ciervo"},{"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},
    {"number":"61","name":"Panda"},{"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},
    {"number":"64","name":"Gavilán"},{"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},
    {"number":"67","name":"Avestruz"},{"number":"68","name":"Jaguar"},{"number":"69","name":"Nutria"},
    {"number":"70","name":"Bisonte"},{"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},
    {"number":"73","name":"Hipopótamo"},{"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"}
  ]'::jsonb;

  v_cent_100 := v_ext_77 || '[
    {"number":"76","name":"Gallo Negro"},{"number":"77","name":"León Blanco"},{"number":"78","name":"Gavilán Real"},
    {"number":"79","name":"Fénix"},{"number":"80","name":"Murciélago"},{"number":"81","name":"Pelícano Real"},
    {"number":"82","name":"Búfalo"},{"number":"83","name":"Búho"},{"number":"84","name":"Pavo Real Blanco"},
    {"number":"85","name":"Tucán Dorado"},{"number":"86","name":"Pantera Negra"},{"number":"87","name":"Águila Real"},
    {"number":"88","name":"Tigre Blanco"},{"number":"89","name":"Anguila"},{"number":"90","name":"Cobra"},
    {"number":"91","name":"Puma Dorado"},{"number":"92","name":"Delfín Rosado"},{"number":"93","name":"Ballena Azul"},
    {"number":"94","name":"Alacrán Rojo"},{"number":"95","name":"Caimán Verde"},{"number":"96","name":"Venado Real"},
    {"number":"97","name":"Loro"},{"number":"98","name":"Tiburón Blanco"},{"number":"99","name":"Centena Dorada"}
  ]'::jsonb;

  v_selva_103 := v_std_38 || '[
    {"number":"37","name":"Tortuga"},{"number":"38","name":"Búfalo"},{"number":"39","name":"Lechuza"},
    {"number":"40","name":"Avispa"},{"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},
    {"number":"43","name":"Mariposa"},{"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},
    {"number":"46","name":"Puma"},{"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},
    {"number":"49","name":"Pereza"},{"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},
    {"number":"52","name":"Pulpo"},{"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},
    {"number":"55","name":"Oso Hormiguero"},{"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},
    {"number":"58","name":"Hormiga"},{"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},
    {"number":"61","name":"Panda"},{"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},
    {"number":"64","name":"Gavilán"},{"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},
    {"number":"67","name":"Avestruz"},{"number":"68","name":"Jaguar"},{"number":"69","name":"Conejo"},
    {"number":"70","name":"Bisonte"},{"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},
    {"number":"73","name":"Hipopótamo"},{"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"},
    {"number":"76","name":"Rinoceronte"},{"number":"77","name":"Pingüino"},{"number":"78","name":"Antílope"},
    {"number":"79","name":"Calamar"},{"number":"80","name":"Murciélago"},{"number":"81","name":"Cuervo"},
    {"number":"82","name":"Cucaracha"},{"number":"83","name":"Búho"},{"number":"84","name":"Camarón"},
    {"number":"85","name":"Hamster"},{"number":"86","name":"Buey"},{"number":"87","name":"Cabra"},
    {"number":"88","name":"Erizo de mar"},{"number":"89","name":"Anguila"},{"number":"90","name":"Hurón"},
    {"number":"91","name":"Morrocoy"},{"number":"92","name":"Cisne"},{"number":"93","name":"Gaviota"},
    {"number":"94","name":"Paují"},{"number":"95","name":"Escarabajo"},{"number":"96","name":"Caballito de mar"},
    {"number":"97","name":"Loro"},{"number":"98","name":"Cocodrilo"},{"number":"99","name":"Halcón"},
    {"number":"A","name":"Comodín A (Leoncito)","multiplier":150},
    {"number":"B","name":"Comodín B (Selva Plus)","multiplier":200}
  ]'::jsonb;

  -- A) Actualizar productos Animalitos existentes (conservar IDs y tickets previos)
  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'standard_38',
    animales_json = v_std_38,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo IN ('LA', 'GR');

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'extended_77',
    animales_json = v_ext_77,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GA';

  UPDATE public.loterias_sorteos
  SET
    multiplicador = 80,
    horarios_json = v_h_815_2015,
    conjunto_animales = 'selva_103',
    animales_json = v_selva_103,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'SP';

  UPDATE public.loterias_sorteos
  SET
    nombre = 'El Guacharito Millonario',
    horarios_json = v_h_830_1930,
    conjunto_animales = 'centena_100',
    animales_json = v_cent_100,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GU';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'centena_100',
    animales_json = v_cent_100,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'LC';

  -- Actualizar horarios de Tripletas base (TLA, TGR, TGA) para incluir 08:00 AM
  UPDATE public.loterias_sorteos
  SET horarios_json = v_h_8_19
  WHERE codigo IN ('TLA', 'TGR', 'TGA')
    AND tipo_juego_id = v_tripleta_id;

  -- B) Insertar Animalitos faltantes de loteriadehoy.com y resultados.tuazar.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('LA2', 'Lotto Activo 2 (Monje Millonario)', 60, 'extended_77', v_ext_77, v_h_805_1905, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CP', 'Cantera Plus / Centena Plus', 80, 'centena_100', v_cent_100, v_h_815_1915, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LAI', 'Lotto Activo RD Int', 30, 'standard_38', v_std_38, v_h_830_1930, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LARD', 'Lotto Activo RDominicana', 30, 'standard_38', v_std_38, v_h_855_1955, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('MA40', 'Mega Animal 40', 32, 'mega_40', v_mega_40, v_h_9_20, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CA', 'Cinturón / Centena Animalitos', 80, 'centena_100', v_cent_100, v_h_8_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CHA', 'Chance con Animalitos', 30, 'mega_40', v_mega_40, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CHB', 'Chance con Animalitos B', 30, 'mega_40', v_mega_40, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('RA', 'Ruleta Activa', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('RR', 'Ruleta Royal', 30, 'standard_38', v_std_38, v_h_830_2030, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GM', 'Granja Millonaria', 30, 'standard_38', v_std_38, v_h_9_20, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GMZ', 'Granja Millonaria (Granjazo)', 60, 'extended_77', v_ext_77, v_h_930_2030, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LRA', 'La Ricachona (Animalitos)', 30, 'standard_38', v_std_38, v_h_810_1910, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('JM', 'Jungla Millonaria', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('ARJ', 'El Arrejuntao (Animalitos)', 60, 'centena_100', v_cent_100, '["10:00","13:00","16:00","19:00","23:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('TGN', 'Tropi Gana', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GTZ', 'Gatazo', 60, 'extended_77', v_ext_77, v_h_940_1940, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LGT', 'Lotto Gato', 30, 'centena_100', v_cent_100, v_h_910_1910, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOF', 'Animalitos Oriente - Fieras', 30, 'standard_38', v_std_38, v_h_9_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOB', 'Animalitos Oriente - Bichitos', 30, 'standard_38', v_std_38, v_h_915_1815, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOM', 'Animalitos Oriente - Mascotas', 30, 'standard_38', v_std_38, v_h_930_1830, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('TPP', 'Triple Popular (Animalitos)', 30, 'standard_38', v_std_38, v_h_9_21, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    conjunto_animales = EXCLUDED.conjunto_animales,
    animales_json = EXCLUDED.animales_json,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;

  -- C) Actualizar Triples existentes
  UPDATE public.loterias_sorteos
  SET
    nombre = 'Trío Activo / El Patronus',
    horarios_json = v_h_8_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TA';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TF';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = '["12:45","16:45","19:05"]'::jsonb,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TZ';

  UPDATE public.loterias_sorteos
  SET
    nombre = 'Triple Chance / En Línea',
    horarios_json = v_h_9_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TC';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = '["10:00","12:00","14:00","16:00","19:00"]'::jsonb,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TZM';

  -- D) Insertar Triples faltantes de loteriadehoy.com y resultados.tuazar.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('TT', 'Triple Táchira', 600, 'triple_1000', '[]'::jsonb, '["13:15","16:45","22:10"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TDR', 'Triple Dorado', 600, 'triple_1000', '[]'::jsonb, '["08:00","09:00","10:00","11:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TCC', 'Triple Caracas', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","19:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TCL', 'Triple Caliente', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","19:10"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('LRT', 'La Ricachona (Triple)', 600, 'triple_1000', '[]'::jsonb, v_h_805_1905, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TPC', 'Triple Centena', 600, 'triple_1000', '[]'::jsonb, v_h_8_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TLG', 'Triple Lago', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","22:15"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TGN3', 'Triple Gana', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:00","22:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TGT3', 'Triple Gato', 600, 'triple_1000', '[]'::jsonb, '["12:45","16:45","19:45"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TFT', 'Triple Fortuna', 600, 'triple_1000', '[]'::jsonb, '["10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('SGN', 'Super Gana', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:00","22:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('NPG', 'Ñapa Gana', 600, 'triple_1000', '[]'::jsonb, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TPL', 'Triple Popular (Triples)', 600, 'triple_1000', '[]'::jsonb, v_h_9_21, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('ARJ3', 'El Arrejuntao (Triple)', 600, 'triple_1000', '[]'::jsonb, '["10:00","13:00","16:00","19:00","23:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;

  -- E) Insertar Terminales (2 dígitos 00–99) de loteriadehoy.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('TMT', 'Terminal Trío', 60, 'terminal_100', '[]'::jsonb, v_h_8_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000),
    ('TMG', 'Terminal La Granjita', 60, 'terminal_100', '[]'::jsonb, v_h_805_1805, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000),
    ('LRC', 'La Ruca', 60, 'terminal_100', '[]'::jsonb, v_h_915_1815, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;
END $$;

-- 3. Actualizar mhplay_create_product para soportar mega_40 y centena_100 dinámicamente
DROP FUNCTION IF EXISTS public.mhplay_create_product(
  TEXT, TEXT, NUMERIC, TEXT, JSONB, JSONB, INTEGER, NUMERIC, NUMERIC, TEXT,
  BIGINT, INTEGER, NUMERIC, NUMERIC, BIGINT
);

CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.',
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_tj public.tipos_juego;
  v_ref public.loterias_sorteos;
  v_set TEXT;
  v_animals JSONB;
  v_sel INTEGER;
  v_com NUMERIC;
  v_cupo NUMERIC;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF p_tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_tipo_juego_id;
  END IF;
  IF v_tj.id IS NULL THEN
    IF p_animal_set = 'triple_1000' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
    ELSIF p_animal_set = 'terminal_100' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
    ELSE
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
    END IF;
  END IF;

  IF p_producto_referencia_id IS NOT NULL THEN
    SELECT * INTO v_ref FROM public.loterias_sorteos WHERE id = p_producto_referencia_id;
  END IF;

  v_set := COALESCE(
    NULLIF(TRIM(COALESCE(p_animal_set, '')), ''),
    v_ref.conjunto_animales,
    v_tj.conjunto_elementos,
    'standard_38'
  );

  IF v_set IN ('triple_1000', 'terminal_100') OR v_tj.formato_numero IN ('triple_3d', 'dos_digitos') THEN
    v_animals := '[]'::jsonb;
  ELSIF v_ref.id IS NOT NULL AND jsonb_array_length(COALESCE(v_ref.animales_json, '[]'::jsonb)) > 0 AND p_animals IS NULL THEN
    v_animals := v_ref.animales_json;
    v_set := v_ref.conjunto_animales;
  ELSIF v_set = 'selva_103' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'selva_103' LIMIT 1;
  ELSIF v_set = 'centena_100' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'centena_100' LIMIT 1;
  ELSIF v_set = 'mega_40' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'mega_40' LIMIT 1;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  v_sel := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, v_tj.selecciones_por_jugada, 1)));
  v_com := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, v_tj.comision_base_pct, 15))), 2);
  v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, p_max_bet, v_tj.cupo_base_max, 5000)), 2);

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(10000, COALESCE(p_payout_multiplier, v_tj.multiplicador_defecto, 30))),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, v_cupo, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE, FALSE,
    v_tj.id, v_sel, v_com, v_cupo, v_ref.id
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_created));
END;
$$;

-- 4. Actualizar mhplay_master_publish_or_edit_draw con:
--    * Protección automática de ediciones manuales (p_skip_if_manual)
--    * Estado de conciliación dual (conciliacion_estado, fuente_secundaria, numero_secundario)
--    * Preservación del nombre oficial de animalito recibido de las fuentes
--    * Preservación de la evaluación en cascada (incluyendo Tripletas de 11 sorteos)
DROP FUNCTION IF EXISTS public.mhplay_master_publish_or_edit_draw(
  BIGINT, TEXT, TEXT, TEXT, TEXT, BIGINT, JSONB
);

CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL,
  p_skip_if_manual BOOLEAN DEFAULT FALSE,
  p_conciliacion_estado TEXT DEFAULT NULL,
  p_fuente_secundaria TEXT DEFAULT NULL,
  p_numero_secundario TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_payload_animal TEXT := LEFT(TRIM(COALESCE(p_raw_payload ->> 'animal_name', '')), 40);
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_conciliacion TEXT := CASE
    WHEN p_conciliacion_estado IN ('unico', 'coincide', 'discrepancia', 'manual') THEN p_conciliacion_estado
    WHEN p_origen = 'api' THEN 'unico'
    ELSE 'manual'
  END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF v_origen = 'manual' THEN
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
      RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF v_time !~ '^([01]\d|2[0-3]):[0-5]\d$' THEN
      RAISE EXCEPTION 'Horario "%" inválido para sincronización automática.', v_time USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  IF v_payload_animal <> ''
     AND v_prod.conjunto_animales NOT IN ('triple_1000', 'terminal_100')
     AND COALESCE(v_prod.selecciones_por_jugada, 1) = 1
     AND (v_prod.conjunto_animales IN ('centena_100', 'mega_40', 'custom') OR v_animal LIKE '#%') THEN
    v_animal := v_payload_animal;
  END IF;

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF COALESCE(p_skip_if_manual, FALSE)
     AND v_existing.id IS NOT NULL
     AND (v_existing.origen = 'manual' OR v_existing.editado_at IS NOT NULL) THEN
    RETURN jsonb_build_object(
      'edited', FALSE,
      'skipped_manual', TRUE,
      'result', jsonb_build_object(
        'id', v_existing.id,
        'product_id', v_existing.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', v_existing.fecha_sorteo::text,
        'draw_time', v_existing.hora_sorteo,
        'winning_number', v_existing.numero_ganador,
        'winning_animal', v_existing.animal_ganador,
        'winning_tickets_count', v_existing.tickets_ganadores,
        'total_payout', v_existing.total_premios::float8,
        'origen', v_existing.origen,
        'conciliacion_estado', v_existing.conciliacion_estado,
        'fuente_secundaria', v_existing.fuente_secundaria,
        'numero_secundario', v_existing.numero_secundario,
        'provider_id', v_existing.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = v_existing.provider_id),
        'published_by_name', COALESCE((SELECT nombre FROM public.usuarios WHERE id = v_existing.publicado_por_id), 'Sistema API'),
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = v_existing.editado_por_id),
        'editado_at', CASE WHEN v_existing.editado_at IS NOT NULL THEN to_char(v_existing.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(v_existing.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
    );
  END IF;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
      WHERE t.estado = 'pagado'
        AND (
          (
            a.producto_id = p_product_id
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
            AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
          )
          OR (
            ls.producto_referencia_id = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
          )
          OR (
            COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
            AND a.fecha_sorteo BETWEEN (v_date - INTERVAL '14 days')::DATE AND v_date
            AND EXISTS (
              SELECT 1
              FROM public.mhplay_tripleta_window_slots(
                COALESCE(ref.horarios_json, ls.horarios_json),
                a.fecha_sorteo,
                a.hora_sorteo,
                11
              ) ws
              WHERE ws.slot_date = v_date
                AND ws.slot_time = v_time
            )
          )
        )
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, conciliacion_estado,
    fuente_secundaria, numero_secundario, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, v_origen, v_conciliacion,
    NULLIF(LEFT(TRIM(COALESCE(p_fuente_secundaria, '')), 60), ''),
    NULLIF(LEFT(TRIM(COALESCE(p_numero_secundario, '')), 20), ''),
    p_provider_id, p_raw_payload,
    v_me.id,
    CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    conciliacion_estado = EXCLUDED.conciliacion_estado,
    fuente_secundaria = COALESCE(EXCLUDED.fuente_secundaria, public.sorteo_results.fuente_secundaria),
    numero_secundario = COALESCE(EXCLUDED.numero_secundario, public.sorteo_results.numero_secundario),
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = CASE WHEN v_origen = 'manual' OR public.sorteo_results.numero_ganador <> EXCLUDED.numero_ganador THEN v_me.id ELSE public.sorteo_results.editado_por_id END,
    editado_at = CASE WHEN v_origen = 'manual' OR public.sorteo_results.numero_ganador <> EXCLUDED.numero_ganador THEN NOW() ELSE public.sorteo_results.editado_at END
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'skipped_manual', FALSE,
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'conciliacion_estado', sr.conciliacion_estado,
        'fuente_secundaria', sr.fuente_secundaria,
        'numero_secundario', sr.numero_secundario,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

-- 5. Consultas históricas de >= 15 días sin truncamiento en Resultados y Tickets
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_master_get_sorteo_results(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'results', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sr.id,
          'product_id', sr.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', sr.fecha_sorteo::text,
          'draw_time', sr.hora_sorteo,
          'winning_number', sr.numero_ganador,
          'winning_animal', sr.animal_ganador,
          'winning_tickets_count', sr.tickets_ganadores,
          'total_payout', sr.total_premios::float8,
          'origen', sr.origen,
          'conciliacion_estado', sr.conciliacion_estado,
          'fuente_secundaria', sr.fuente_secundaria,
          'numero_secundario', sr.numero_secundario,
          'provider_id', sr.provider_id,
          'provider_name', ap.nombre,
          'published_by_name', COALESCE(pub.nombre, 'Sistema API'),
          'editado_by_name', ed.nombre,
          'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY sr.fecha_sorteo DESC, sr.hora_sorteo DESC, sr.id DESC
      )
      FROM (
        SELECT *
        FROM public.sorteo_results
        WHERE (v_from IS NULL OR fecha_sorteo >= v_from)
          AND (v_to IS NULL OR fecha_sorteo <= v_to)
          AND (v_from IS NOT NULL OR v_to IS NOT NULL OR v_date IS NULL OR fecha_sorteo = v_date)
          AND (COALESCE(p_product_id, 0) = 0 OR producto_id = p_product_id)
        ORDER BY fecha_sorteo DESC, hora_sorteo DESC, id DESC
        LIMIT 5000
      ) sr
      JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
      LEFT JOIN public.api_providers ap ON ap.id = sr.provider_id
      LEFT JOIN public.usuarios pub ON pub.id = sr.publicado_por_id
      LEFT JOIN public.usuarios ed ON ed.id = sr.editado_por_id
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_get_draws(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'draws', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'product_id', r.producto_id,
          'product_name', r.product_name,
          'product_code', r.product_code,
          'draw_date', r.fecha_sorteo::text,
          'draw_time', r.hora_sorteo,
          'winning_number', r.numero_ganador,
          'winning_animal', r.animal_ganador,
          'winning_tickets_count', r.tickets_ganadores,
          'total_payout', r.total_premios::float8,
          'published_by_name', r.published_by_name,
          'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
      )
      FROM (
        SELECT r.*, ls.nombre AS product_name, ls.codigo AS product_code, u.nombre AS published_by_name
        FROM public.resultados_sorteos r
        JOIN public.loterias_sorteos ls ON ls.id = r.producto_id
        JOIN public.usuarios u ON u.id = r.publicado_por_id
        WHERE (v_from IS NULL OR r.fecha_sorteo >= v_from)
          AND (v_to IS NULL OR r.fecha_sorteo <= v_to)
          AND (v_from IS NOT NULL OR v_to IS NOT NULL OR v_date IS NULL OR r.fecha_sorteo = v_date)
          AND (COALESCE(p_product_id, 0) = 0 OR r.producto_id = p_product_id)
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
        LIMIT 5000
      ) r
    ), '[]'::jsonb)
  );
END;
$$;

-- Ampliar límite de mhplay_get_tickets para consultas de 15+ días en Reportes
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_ticket(t.id) ORDER BY t.id DESC)
      FROM (
        SELECT t.id
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (v_from IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from)
          AND (v_to IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to)
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT 2500
      ) t
    ), '[]'::jsonb)
  );
END;
$$;

-- 6. Seed idempotente de fuentes oficiales en api_providers (Lotería de Hoy ↔ TuAzar)
INSERT INTO public.api_providers (
  nombre, tipo, endpoint_url, intervalo_minutos, mapeo_productos_json, activo
)
SELECT
  v.nombre,
  v.tipo,
  v.endpoint_url,
  v.intervalo_minutos,
  v.mapeo_productos_json,
  TRUE
FROM (
  VALUES
    (
      'Lotería de Hoy — Animalitos (Principal)',
      'loteriadehoy',
      'https://loteriadehoy.com/animalitos/resultados/',
      2,
      '{
        "lotto activo": "LA",
        "la granjita": "GR",
        "lotto activo 2": "LA2",
        "monje millonario": "LA2",
        "guacharo activo": "GA",
        "el guacharito": "GU",
        "guacharito millonario": "GU",
        "selva plus": "SP",
        "centena plus": "CP",
        "cantera plus": "CP",
        "lotto activo rd int": "LAI",
        "lotto internacional": "LAI",
        "lotto activo rdominicana": "LARD",
        "mega animal 40": "MA40",
        "centena animalitos": "CA",
        "cinturon animalitos": "CA",
        "culebra animalitos": "CA",
        "chance con animalitos": "CHA",
        "chance con animalitos b": "CHB",
        "ruleta activa": "RA",
        "ruleta royal": "RR",
        "granja millonaria": "GM",
        "granja millonaria granjazo": "GMZ",
        "la ricachona": "LRA",
        "jungla millonaria": "JM",
        "loto chaima": "LC",
        "el arrejuntao": "ARJ",
        "tropi gana": "TGN",
        "gatazo": "GTZ",
        "lotto gato": "LGT",
        "animalitos oriente fieras": "AOF",
        "animalitos oriente bichitos": "AOB",
        "animalitos oriente mascotas": "AOM",
        "triple popular": "TPP"
      }'::jsonb
    ),
    (
      'Lotería de Hoy — Loterías y Triples (Principal)',
      'loteriadehoy',
      'https://loteriadehoy.com/loterias/resultados/',
      2,
      '{
        "trio activo": "TA",
        "el patronus": "TA",
        "triple facil": "TF",
        "triple zulia": "TZ",
        "triple chance": "TC",
        "chance en linea": "TC",
        "triple zamorano": "TZM",
        "triple tachira": "TT",
        "triple dorado": "TDR",
        "triple caracas": "TCC",
        "triple caliente": "TCL",
        "la ricachona": "LRT",
        "triple centena": "TPC",
        "triple lago": "TLG",
        "triple gana": "TGN3",
        "triple gato": "TGT3",
        "triple fortuna": "TFT",
        "super gana": "SGN",
        "napa gana": "NPG",
        "terminal trio": "TMT",
        "terminal la granjita": "TMG",
        "la ruca": "LRC"
      }'::jsonb
    ),
    (
      'TuAzar — Animalitos (Respaldo)',
      'tuazar',
      'https://resultados.tuazar.com/loteria/animalitos/resultados/',
      2,
      '{
        "lotto activo": "LA",
        "la granjita": "GR",
        "lotto activo 2": "LA2",
        "guacharo activo": "GA",
        "guacharito millonario": "GU",
        "selva plus": "SP",
        "lotto activo rd internacional": "LAI",
        "lotto activo rd int": "LAI",
        "lotto activo rdominicana": "LARD",
        "mega animal 40": "MA40",
        "chance con animalitos": "CHA",
        "ruleta activa": "RA",
        "granja millonaria": "GM",
        "jungla millonaria": "JM",
        "loto chaima": "LC",
        "el arrejuntao": "ARJ",
        "tropi gana": "TGN",
        "triple popular": "TPP"
      }'::jsonb
    ),
    (
      'TuAzar — Loterías y Triples (Respaldo)',
      'tuazar',
      'https://resultados.tuazar.com/loteria/resultados/',
      2,
      '{
        "trio activo": "TA",
        "triple facil": "TF",
        "triple zulia": "TZ",
        "triple chance": "TC",
        "triple zamora": "TZM",
        "triple tachira": "TT",
        "triple dorado": "TDR",
        "triple caracas": "TCC",
        "triple caliente": "TCL",
        "triple centena": "TPC",
        "triple lago": "TLG",
        "triple gana": "TGN3",
        "super gana": "SGN",
        "triple popular": "TPL",
        "el arrejuntao": "ARJ3"
      }'::jsonb
    )
) AS v(nombre, tipo, endpoint_url, intervalo_minutos, mapeo_productos_json)
WHERE NOT EXISTS (
  SELECT 1 FROM public.api_providers ap WHERE ap.endpoint_url = v.endpoint_url
);

-- 7. Soporte de Comodines (A = 160x Leoncito, B = 200x Selva Plus) en normalización y venta
CREATE OR REPLACE FUNCTION public.mhplay_normalize_animal(p_raw TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_upper TEXT := REGEXP_REPLACE(UPPER(v_t), '\s+', ' ', 'g');
  v_num INTEGER;
BEGIN
  IF v_upper IN ('A', '0A', 'COMODIN A', 'COMODÍN A', 'LEONCITO') THEN
    RETURN 'A';
  END IF;
  IF v_upper IN ('B', '0B', 'COMODIN B', 'COMODÍN B', 'SELVA PLUS') THEN
    RETURN 'B';
  END IF;
  IF v_t = '0' OR v_t = '00' THEN
    RETURN v_t;
  END IF;
  IF v_t ~ '^\d+$' THEN
    v_num := v_t::INTEGER;
    IF v_num = 0 THEN
      RETURN '0';
    ELSIF v_num < 10 THEN
      RETURN '0' || v_num::TEXT;
    ELSE
      RETURN v_num::TEXT;
    END IF;
  END IF;
  RETURN v_upper;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
