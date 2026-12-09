-- ============================================================================
-- MHplay — Migración 018: Actualización de El Guacharito Millonario (GU)
-- Pagos: 70x base, Comodín 99 a 150x, 101 figuras, horarios de 08:30 a 19:30 (media hora)
-- ============================================================================

DO $$
DECLARE
  v_anim_id BIGINT;
  v_std_38 JSONB;
  v_ext_77 JSONB;
  v_cent_100 JSONB;
  v_guacharito_101 JSONB;
  v_h_gu JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30"]'::jsonb;
BEGIN
  SELECT id INTO v_anim_id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;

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

  -- 101 figures with number '99' as comodin paying 150x
  v_guacharito_101 := (
    SELECT jsonb_agg(
      CASE 
        WHEN elem->>'number' = '99' THEN jsonb_build_object('number', '99', 'name', 'Comodín (Centena Dorada)', 'multiplier', 150)
        ELSE elem
      END
    )
    FROM jsonb_array_elements(v_cent_100) AS elem
  );

  UPDATE public.loterias_sorteos
  SET
    nombre = 'El Guacharito Millonario',
    multiplicador = 70,
    conjunto_animales = 'guacharito_101',
    animales_json = v_guacharito_101,
    horarios_json = v_h_gu,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GU';
END $$;
NOTIFY pgrst, 'reload schema';
