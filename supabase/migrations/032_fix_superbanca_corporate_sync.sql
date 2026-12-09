-- ============================================================================
-- MHplay — Migración 032: Sincronización exacta Superbanca / Banca / Listero
-- entre la tabla superior de usuarios y Configuración Corporativa por producto
-- ============================================================================

-- 1. Cuando una Superbanca edita sin seleccionar Banca/Listero/Agencia,
--    el nodo objetivo es SU propia cuenta Superbanca (p_me.id), no NULL (Global).
CREATE OR REPLACE FUNCTION public.mhplay_resolve_corporate_target_node(
  p_me public.usuarios,
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_target_id BIGINT := NULL;
  v_node public.usuarios;
  v_banca public.usuarios;
  v_listero public.usuarios;
BEGIN
  IF p_agencia_id IS NOT NULL THEN
    SELECT * INTO v_node FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
    IF v_node.id IS NULL THEN
      RAISE EXCEPTION 'La Agencia seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_listero_id IS NOT NULL AND v_node.padre_id IS DISTINCT FROM p_listero_id THEN
      RAISE EXCEPTION 'La Agencia no pertenece al Listero seleccionado.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_node.id) THEN
      RAISE EXCEPTION 'La Agencia no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_node.id;
  ELSIF p_listero_id IS NOT NULL THEN
    SELECT * INTO v_listero FROM public.usuarios WHERE id = p_listero_id AND rol = 'listero';
    IF v_listero.id IS NULL THEN
      RAISE EXCEPTION 'El Listero seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_listero.id) THEN
      RAISE EXCEPTION 'El Listero no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_listero.id;
  ELSIF p_banca_id IS NOT NULL THEN
    SELECT * INTO v_banca FROM public.usuarios WHERE id = p_banca_id AND rol = 'banca';
    IF v_banca.id IS NULL THEN
      RAISE EXCEPTION 'La Banca seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_banca.id;
  ELSE
    IF p_me.rol = 'ROLE_MASTER_ADMIN' THEN
      v_target_id := NULL;
    ELSE
      v_target_id := p_me.id;
    END IF;
  END IF;

  IF v_target_id IS NULL THEN
    IF p_me.rol <> 'ROLE_MASTER_ADMIN' THEN
      RAISE EXCEPTION 'Solo el administrador Máster puede configurar parámetros globales sin nodo.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF p_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(p_me.id, v_target_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red jerárquica.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN v_target_id;
END;
$$;

-- 2. Eliminar reglas huérfanas globales (nodo_id IS NULL, numero_animal IS NULL)
--    que pudieron haberse creado accidentalmente desde una Superbanca.
DELETE FROM public.topes_jugada
WHERE nodo_id IS NULL
  AND numero_animal IS NULL;

GRANT EXECUTE ON FUNCTION public.mhplay_resolve_corporate_target_node(public.usuarios, BIGINT, BIGINT, BIGINT) TO anon, authenticated;
