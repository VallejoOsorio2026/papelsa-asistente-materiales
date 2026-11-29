-- ============================================================
-- 038_contrato_elsa_v1_busqueda.sql
-- Proyecto: Asistente Inteligente de Materiales SAP - PAPELSA
-- ============================================================
-- Ampliacion ADITIVA del contrato Materiales-ELSA V1 (C02):
-- operacion search_materials_by_text.
--
-- ESTADO: preparada en local. NO aplicada a ninguna base.
-- La aplicacion remota es un bloque distinto y autorizado aparte.
--
-- Decisiones (docs/contrato-elsa-v1.md):
--   D1  Sigue siendo V1: contract_version = "1". Sin 1.1 y sin
--       tocar la respuesta de lookup ni de get_inventory_status.
--   D2  Sin INVALID_REQUEST en call_status. Un argumento invalido
--       es un error SQLSTATE 22023 (invalid_parameter_value),
--       lanzado DESPUES del control de acceso y ANTES de leer
--       inventario. REJECTED sigue significando solo "sin
--       sesion valida o perfil inactivo".
--   D3  Sin puntaje interno ni mensajes libres del buscador.
--       Se conservan orden, nivel RN-021 y origen, como
--       metadatos NO factuales.
--
-- Esta operacion responde "que se parece a este texto". NO
-- identifica: toda coincidencia es una SUGERENCIA y debe
-- confirmarse con lookup_material_by_code. Reutiliza
-- consultar_materiales (035) SIN modificarla: el ranking, los
-- sinonimos, las reglas de existencias y la baja (RN-016, 021,
-- 030, 033, 034) siguen siendo del motor.
--
-- Snapshot: la funcion es STABLE. En PostgreSQL, las consultas
-- de una funcion STABLE usan la instantanea de la consulta que
-- la llama, de modo que version activa, inventory y
-- consultar_materiales ven la MISMA carga. No se afirma mas
-- atomicidad que esa; ademas se comprueba explicitamente que la
-- version activa no cambio tras la consulta.
--
-- Se aplica en una transaccion. Reversion: 038_revert.sql.
-- ============================================================

begin;

-- Guarda de colision: aborta si ya existe cualquier funcion con
-- ese nombre, sea cual sea su firma.
do $guard$
begin
  if exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'elsa_v1_search_materials_by_text'
  ) then
    raise exception '038: ya existe public.elsa_v1_search_materials_by_text; no se sobrescribe.';
  end if;
end
$guard$;


-- ============================================================
-- elsa_v1_search_materials_by_text
--
-- Peticion: p_contract_version (cadena '1'), p_query (texto del
-- item, 2-120 caracteres tras recortar) y p_limit (entero 1-15).
-- Nada mas: sin contexto de ELSA, sin cantidad, sin offset.
--
-- Respuesta: contract_version, call_status, inventory, coverage,
-- search, candidates.
--   OK                  inventory/coverage completos, search y
--                       candidates (posiblemente vacio).
--   NO_ACTIVE_INVENTORY inventory/coverage/search null,
--                       candidates [].
--   REJECTED            igual que NO_ACTIVE_INVENTORY.
--   UNAVAILABLE         no lo emite el proveedor.
-- Un fallo tecnico NO se disfraza de lista vacia: se propaga
-- como error de la RPC.
-- ============================================================

CREATE FUNCTION public.elsa_v1_search_materials_by_text(
  p_contract_version text,
  p_query            text,
  p_limit            integer DEFAULT 5
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_query      text;
  v_version_id uuid;
  v_inventory  jsonb;
  v_coverage   jsonb;
  v_engine     jsonb;
  v_candidates jsonb;
begin
  -- 1) Control de acceso PRIMERO: a quien no esta autorizado no se
  --    le valida ni se le devuelve nada, y no se toca el inventario.
  if not public.es_usuario_activo() then
    return jsonb_build_object(
      'contract_version', '1',
      'call_status',      'REJECTED',
      'inventory',        null,
      'coverage',         null,
      'search',           null,
      'candidates',       jsonb_build_array()
    );
  end if;

  -- 2) Validacion de la peticion (D2), antes de consultar
  --    inventario y sin coercion silenciosa.
  if p_contract_version is distinct from '1' then
    raise exception 'contract_version no soportada: se esperaba la cadena "1"'
      using errcode = '22023';
  end if;

  if p_query is null then
    raise exception 'p_query es obligatorio'
      using errcode = '22023';
  end if;
  v_query := regexp_replace(p_query, '^\s+|\s+$', '', 'g');
  if char_length(v_query) < 2 or char_length(v_query) > 120 then
    raise exception 'p_query debe tener entre 2 y 120 caracteres tras recortar'
      using errcode = '22023';
  end if;

  if p_limit is null or p_limit < 1 or p_limit > 15 then
    raise exception 'p_limit debe ser un entero entre 1 y 15'
      using errcode = '22023';
  end if;

  -- 3) Vigencia. Sin version activa utilizable no hubo donde
  --    mirar: NO es una ausencia.
  v_version_id := public.version_datos_activa();
  v_inventory  := case when v_version_id is null
                       then null
                       else public._elsa_v1_inventory(v_version_id) end;

  if v_inventory is null then
    return jsonb_build_object(
      'contract_version', '1',
      'call_status',      'NO_ACTIVE_INVENTORY',
      'inventory',        null,
      'coverage',         null,
      'search',           null,
      'candidates',       jsonb_build_array()
    );
  end if;

  v_coverage := public._elsa_v1_coverage();

  -- 4) Motor existente, sin cambios y sin desplazamiento.
  v_engine := public.consultar_materiales(v_query, p_limit, 0);

  -- Defensa: el motor debe haber leido la version informada.
  if public.version_datos_activa() is distinct from v_version_id
     or coalesce((v_engine ->> 'sin_inventario')::boolean, false) then
    raise exception 'la version activa cambio durante la consulta'
      using errcode = 'XX000';
  end if;

  -- 5) Proyeccion cerrada de campos. No se copia el JSON interno:
  --    sin puntaje, sin mensaje, sin ubicaciones. El orden es el
  --    del motor (ordinality sobre el arreglo).
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'rank',             t.ord,
             'code',             t.r ->> 'material',
             'descripcion',      t.r ->  'descripcion',
             'unidad',           t.r ->  'unidad',
             'material_antiguo', t.r ->  'material_antiguo',
             'match_kind',
               case t.r ->> 'origen'
                 when 'codigo'                 then 'CODE_FIELD'
                 when 'codigo antiguo'         then 'OLD_CODE_FIELD'
                 when 'referencia'             then 'REFERENCE'
                 when 'medida'                 then 'MEASURE'
                 when 'descripcion aproximada' then 'DESCRIPTION_APPROX'
                 when 'descripcion'            then 'DESCRIPTION'
                 else 'OTHER_MATCH'
               end,
             'total_disponible', jsonb_build_object(
               'value',           t.r -> 'total_disponible',
               'rule_reference',  'RN-030',
               'rule_verifiable', false),
             'total_comprometido', jsonb_build_object(
               'value',           t.r -> 'total_comprometido',
               'rule_reference',  'RN-030',
               'rule_verifiable', false),
             'dado_de_baja', jsonb_build_object(
               'value',           t.r -> 'dado_de_baja',
               'rule_reference',  'RN-034',
               'rule_verifiable', false),
             'location_count',   jsonb_array_length(
                                   coalesce(t.r -> 'ubicaciones', '[]'::jsonb)),
             'requires_confirmation', 'lookup_material_by_code'
           )
           order by t.ord
         ), '[]'::jsonb)
    into v_candidates
  from jsonb_array_elements(coalesce(v_engine -> 'resultados', '[]'::jsonb))
       with ordinality as t(r, ord);

  return jsonb_build_object(
    'contract_version', '1',
    'call_status',      'OK',
    'inventory',        v_inventory,
    'coverage',         v_coverage,
    'search', jsonb_build_object(
      'query',            v_query,
      'applied_limit',    p_limit,
      'has_more',         coalesce((v_engine ->> 'hay_mas')::boolean, false),
      'confidence_level', (v_engine ->> 'nivel')::int,
      'identification',   'NOT_AUTHORITATIVE',
      'absence',
        case when jsonb_array_length(v_candidates) > 0 then null
        else jsonb_build_object(
          'reason',        'NOT_RETURNED_BY_SOURCE',
          'authoritative', false,
          'basis',         'La busqueda textual respondio correctamente sobre '
                        || 'la version de inventario indicada y no devolvio '
                        || 'candidatos para este texto. No demuestra que el '
                        || 'material no exista.')
        end
    ),
    'candidates',       v_candidates
  );
end;
$function$;

comment on function public.elsa_v1_search_materials_by_text is
  'Contrato Materiales-ELSA V1: busqueda textual asistida. Devuelve SUGERENCIAS no autoritativas; confirmar con lookup_material_by_code.';


-- ============================================================
-- Descriptor: las tres operaciones de 037, intactas, mas una.
-- CREATE OR REPLACE conserva propietario y ACL; no se tocan.
-- ============================================================

CREATE OR REPLACE FUNCTION public.elsa_v1_get_contract_descriptor()
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'contract_version', '1',
    'operations', jsonb_build_array(
      jsonb_build_object(
        'name',              'lookup_material_by_code',
        'transport_binding', '/rest/v1/rpc/elsa_v1_lookup_material_by_code',
        'deprecated',        false
      ),
      jsonb_build_object(
        'name',              'get_inventory_status',
        'transport_binding', '/rest/v1/rpc/elsa_v1_get_inventory_status',
        'deprecated',        false
      ),
      jsonb_build_object(
        'name',              'get_contract_descriptor',
        'transport_binding', '/rest/v1/rpc/elsa_v1_get_contract_descriptor',
        'deprecated',        false
      ),
      jsonb_build_object(
        'name',              'search_materials_by_text',
        'transport_binding', '/rest/v1/rpc/elsa_v1_search_materials_by_text',
        'deprecated',        false
      )
    ),
    -- Lo que este contrato NO transporta se declara aqui, no
    -- omitiendo claves del payload. El descriptor declara la
    -- capacidad; un null clasificado declara el caso.
    --
    -- Solo extracted_at. Los cuatro campos de coverage SI los
    -- transporta el contrato: llegan nulos por falta de metadata
    -- de ingestion, que es un caso, no una capacidad ausente.
    'unsupported_fields', jsonb_build_array('inventory.extracted_at')
  );
$function$;


-- ============================================================
-- PERMISOS de la nueva RPC: minimo privilegio, mismo patron que
-- 037 (REVOKE a PUBLIC, anon y service_role; EXECUTE solo para
-- authenticated). No se concede nada sobre helpers ni tablas y
-- no se tocan los privilegios por defecto.
-- ============================================================

revoke all on function public.elsa_v1_search_materials_by_text(text, text, integer) from public;
revoke all on function public.elsa_v1_search_materials_by_text(text, text, integer) from anon;
revoke all on function public.elsa_v1_search_materials_by_text(text, text, integer) from service_role;
grant execute on function public.elsa_v1_search_materials_by_text(text, text, integer) to authenticated;

commit;
