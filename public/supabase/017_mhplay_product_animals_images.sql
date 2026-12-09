-- ============================================================================
-- MHplay Migration 017: Figuras e Imágenes por Producto
-- Permite actualizar la lista exacta de figuras/números e image_url por cada
-- producto desde Banca -> Productos (compatible con Taquilla Web y Windows .exe)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_update_product_animals(
  p_id BIGINT,
  p_animals JSONB,
  p_animal_set TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
  v_clean_animals JSONB := '[]'::jsonb;
  v_elem JSONB;
  v_num TEXT;
  v_name TEXT;
  v_img TEXT;
  v_mult NUMERIC;
  v_item JSONB;
  v_set TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Solo el Administrador Máster (Root) puede editar figuras e imágenes de productos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_animals IS NULL OR jsonb_typeof(p_animals) <> 'array' THEN
    RAISE EXCEPTION 'Formato de figuras inválido.' USING ERRCODE = 'P0001';
  END IF;

  FOR v_elem IN SELECT * FROM jsonb_array_elements(p_animals)
  LOOP
    v_num := LEFT(TRIM(COALESCE(v_elem ->> 'number', '')), 12);
    v_name := LEFT(TRIM(COALESCE(v_elem ->> 'name', '')), 60);
    v_img := NULLIF(TRIM(COALESCE(v_elem ->> 'image_url', '')), '');
    IF v_num = '' THEN
      CONTINUE;
    END IF;
    IF v_name = '' THEN
      v_name := v_num;
    END IF;

    v_item := jsonb_build_object(
      'number', v_num,
      'name', v_name
    );

    IF (v_elem ? 'multiplier') AND NULLIF(TRIM(COALESCE(v_elem ->> 'multiplier', '')), '') IS NOT NULL THEN
      BEGIN
        v_mult := (v_elem ->> 'multiplier')::numeric;
        IF v_mult > 0 THEN
          v_item := v_item || jsonb_build_object('multiplier', v_mult);
        END IF;
      EXCEPTION WHEN OTHERS THEN
        NULL;
      END;
    END IF;

    IF v_img IS NOT NULL THEN
      v_item := v_item || jsonb_build_object('image_url', v_img);
    END IF;

    v_clean_animals := v_clean_animals || jsonb_build_array(v_item);
  END LOOP;

  v_set := COALESCE(NULLIF(TRIM(COALESCE(p_animal_set, '')), ''), v_existing.conjunto_animales);

  UPDATE public.loterias_sorteos
  SET
    animales_json = v_clean_animals,
    conjunto_animales = v_set
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_updated));
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_update_product_animals(BIGINT, JSONB, TEXT) TO anon, authenticated;
