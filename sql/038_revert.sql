-- ============================================================
-- 038_revert.sql
-- Proyecto: Asistente Inteligente de Materiales SAP - PAPELSA
-- ============================================================
-- Reversion de 038_contrato_elsa_v1_busqueda.sql.
--
-- Elimina la RPC de busqueda textual y restaura el descriptor al
-- cuerpo EXACTO de 037 (tres operaciones). Los permisos del
-- descriptor se reafirman tal como los dejo 037.
--
-- No toca 035 ni ninguna otra funcion de 037.
-- Transaccional: o se revierte todo o nada.
-- ============================================================

begin;

drop function public.elsa_v1_search_materials_by_text(text, text, integer);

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

-- ACL del descriptor tal como lo fija 037.
revoke all on function public.elsa_v1_get_contract_descriptor() from public;
revoke all on function public.elsa_v1_get_contract_descriptor() from anon;
revoke all on function public.elsa_v1_get_contract_descriptor() from service_role;
grant execute on function public.elsa_v1_get_contract_descriptor() to authenticated;

commit;
