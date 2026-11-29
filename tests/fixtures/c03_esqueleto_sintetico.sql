-- ============================================================
-- tests/fixtures/c03_esqueleto_sintetico.sql
-- ============================================================
-- Esqueleto MINIMO y SINTETICO para probar 037/038 en una
-- PostgreSQL local DESECHABLE. NO es Supabase y NO es el motor.
--
-- ESTADO: escrito en C03 y NUNCA ejecutado (no hay base local
-- disponible). Su sintaxis no esta validada: tratarlo como borrador
-- hasta la primera ejecucion.
--
-- QUE ES:
--   * roles anon / authenticated / service_role (sin login);
--   * auth.uid() leyendo el parametro de sesion m1c.uid, que es la
--     convencion de tests/m1c_contrato_v1.sh. NO es un JWT real;
--   * tablas minimas con las columnas que 037/038 usan;
--   * es_usuario_activo, version_datos_activa (iguales a 005 y 007),
--     normalizar_texto y es_material_baja SIMPLIFICADAS;
--   * consultar_materiales: un MOTOR SUSTITUTO. Respeta firma, forma
--     del JSON y errores de 035, pero NO su ranking ni sus sinonimos.
--
-- QUE NO PRUEBA: el ranking real, errata, sinonimos, referencia o
-- medida, ni el orden de la baja del motor real. Esos casos quedan
-- NO ACREDITADOS hasta contar con una reconstruccion fiel de 035
-- (sql/ no reconstruye la base completa: PENDIENTE-022).
--
-- SEGURIDAD: aborta si la base no se llama m1c_*, m1d_* o c03_*, o
-- si ya existe el esquema auth (Supabase) o la tabla perfiles. Solo
-- datos inventados; ningun dato de PAPELSA.
-- ============================================================

do $guard$
begin
  if current_database() !~ '^(m1c|m1d|c03)_' then
    raise exception 'esqueleto: el nombre de la base debe empezar por m1c_, m1d_ o c03_ (es %)', current_database();
  end if;
  if exists (select 1 from pg_namespace where nspname = 'auth') then
    raise exception 'esqueleto: ya existe el esquema auth; no es una base vacia desechable';
  end if;
  if to_regclass('public.perfiles') is not null then
    raise exception 'esqueleto: ya existe public.perfiles; no es una base vacia desechable';
  end if;
end
$guard$;

begin;

do $roles$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin;
  end if;
end
$roles$;

create schema auth;
create function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('m1c.uid', true), '')::uuid $$;

create table public.perfiles (
  id     uuid primary key,
  activo boolean not null default true
);

create table public.versiones_datos (
  id              uuid primary key,
  numero          integer,
  estado          text not null,
  iniciado_en     timestamptz not null default now(),
  finalizado_en   timestamptz,
  filas_cargadas  integer,
  archivo_nombre  text
);

create table public.inventario_materiales (
  id                      bigserial primary key,
  version_id              uuid not null references public.versiones_datos(id),
  material                text not null,
  material_antiguo        text,
  texto_breve_material    text,
  unidad_medida_base      text,
  stock_libre_utilizacion numeric,
  stock_consignacion      numeric,
  stock_proyectos         numeric,
  centro                  text,
  almacen                 text,
  ubicacion               text,
  ambito_ubicacion        text
);

create function public.es_usuario_activo() returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.perfiles where id = auth.uid() and activo = true); $$;

create function public.version_datos_activa() returns uuid
language sql stable security definer set search_path = public
as $$ select id from public.versiones_datos where estado = 'activa'
      order by iniciado_en desc limit 1; $$;

-- SIMPLIFICADAS (las reales usan unaccent y reglas propias).
create function public.normalizar_texto(t text) returns text
language sql immutable as $$ select lower(coalesce(t, '')) $$;

create function public.es_material_baja(t text) returns boolean
language sql immutable
as $$ select t ~ '(^|[^a-z])(borrar|bloqueado|anulado)([^a-z]|$)' $$;

-- MOTOR SUSTITUTO con la firma y la forma de salida de 035.
create function public.consultar_materiales(
  p_consulta text, p_limite integer default 5, p_desde integer default 0)
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $f$
declare
  v_ver   uuid;
  v_max   integer;
  v_todas jsonb;
  v_total integer;
  v_orig  text;
  v_nivel smallint;
  q       text := public.normalizar_texto(p_consulta);
begin
  if not public.es_usuario_activo() then
    raise exception 'Se requiere sesion activa.';
  end if;
  v_ver := public.version_datos_activa();
  if v_ver is null then
    return jsonb_build_object('nivel', 0, 'total', 0, 'sin_inventario', true,
      'mensaje', 'SUSTITUTO', 'resultados', '[]'::jsonb);
  end if;
  v_max := least(p_desde + p_limite, 15);

  select jsonb_agg(to_jsonb(r) order by r.ord), count(*) into v_todas, v_total
  from (
    select g.*, row_number() over (order by g.dado_de_baja, g.puntaje desc, g.material) as ord
    from (
      select f.material,
             max(f.texto_breve_material) as descripcion,
             max(case when f.material = p_consulta then 100
                      when f.material_antiguo = p_consulta then 90 else 40 end) as puntaje,
             case when bool_or(f.material = p_consulta) then 'codigo'
                  when bool_or(f.material_antiguo = p_consulta) then 'codigo antiguo'
                  else 'descripcion' end as origen,
             max(f.unidad_medida_base) as unidad,
             max(f.material_antiguo) as material_antiguo,
             sum(coalesce(f.stock_libre_utilizacion,0) + coalesce(f.stock_consignacion,0)) as total_disponible,
             sum(coalesce(f.stock_proyectos,0)) as total_comprometido,
             bool_or(public.es_material_baja(public.normalizar_texto(f.texto_breve_material))) as dado_de_baja,
             jsonb_agg(jsonb_build_object('centro', f.centro, 'almacen', f.almacen,
               'ubicacion', f.ubicacion, 'ambito', f.ambito_ubicacion,
               'disponible', coalesce(f.stock_libre_utilizacion,0) + coalesce(f.stock_consignacion,0),
               'comprometido', coalesce(f.stock_proyectos,0)) order by f.almacen) as ubicaciones
      from public.inventario_materiales f
      where f.version_id = v_ver
        and (f.material = p_consulta or f.material_antiguo = p_consulta
             or not exists (select 1 from unnest(string_to_array(q, ' ')) w
                            where w <> '' and position(w in public.normalizar_texto(f.texto_breve_material)) = 0))
      group by f.material
    ) g
    order by g.dado_de_baja, g.puntaje desc, g.material
    limit v_max
  ) r;

  if v_total is null or v_total = 0 then
    return jsonb_build_object('nivel', 1, 'total', 0, 'hay_mas', false,
      'mensaje', 'SUSTITUTO', 'resultados', '[]'::jsonb);
  end if;
  v_orig := v_todas->0->>'origen';
  if v_orig = 'codigo' and v_total = 1 then
    return jsonb_build_object('nivel', 5, 'total', 1, 'hay_mas', false,
      'mensaje', 'SUSTITUTO', 'resultados', jsonb_build_array(v_todas->0));
  end if;
  v_nivel := case when v_orig in ('codigo','codigo antiguo') then 4 else 3 end;
  return jsonb_build_object('nivel', v_nivel, 'total', v_total,
    'hay_mas', (v_total >= v_max and v_max < 15), 'mostrados', v_total,
    'mensaje', 'SUSTITUTO', 'resultados', v_todas);
end;
$f$;

-- ACL legado de 035 (PUBLIC/anon incluidos): se reproduce a proposito.
grant execute on function public.consultar_materiales(text, integer, integer) to public;

-- ---------------- DATOS SINTETICOS ----------------
insert into public.perfiles (id, activo) values
  ('11111111-1111-1111-1111-111111111111', true),
  ('22222222-2222-2222-2222-222222222222', false);

insert into public.versiones_datos
  (id, numero, estado, iniciado_en, finalizado_en, filas_cargadas, archivo_nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000017', 17, 'activa',
   '2026-01-01 00:00:00+00', '2026-01-01 00:10:00+00', 4, 'sintetico.xlsx');

insert into public.inventario_materiales
  (version_id, material, material_antiguo, texto_breve_material, unidad_medida_base,
   stock_libre_utilizacion, stock_consignacion, stock_proyectos, centro, almacen, ubicacion, ambito_ubicacion) values
  ('aaaaaaaa-0000-0000-0000-000000000017', '10000001', null, 'RODAMIENTO 6205 SKF (SINTETICO)', 'UN', 6, 0, 0, 'P000', 'A000', 'E-01', 'molino'),
  ('aaaaaaaa-0000-0000-0000-000000000017', '10000001', null, 'RODAMIENTO 6205 SKF (SINTETICO)', 'UN', 0, 0, 0, 'P000', 'A001', null,   'planta'),
  ('aaaaaaaa-0000-0000-0000-000000000017', '10000003', '000123', 'RETENEDOR 110X142X15', 'UN', 2, 0, 1, 'P000', 'A000', 'E-02', 'molino'),
  ('aaaaaaaa-0000-0000-0000-000000000017', '10000004', null, 'RODAMIENTO 6205 BORRAR', 'UN', 1, 0, 0, 'P000', 'A000', 'E-03', 'molino');

-- 10000002 NO existe a proposito: el lookup no debe caer a similitud.

commit;
