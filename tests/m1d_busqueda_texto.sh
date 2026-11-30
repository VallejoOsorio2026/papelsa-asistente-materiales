#!/usr/bin/env bash
# ============================================================
# tests/m1d_busqueda_texto.sh
# Proyecto: Asistente Inteligente de Materiales SAP - PAPELSA
# ============================================================
# Pruebas del PROVEEDOR para la ampliacion C02 del contrato V1:
# elsa_v1_search_materials_by_text (sql/038_contrato_elsa_v1_busqueda.sql)
# y su reversion (sql/038_revert.sql).
#
# Dos niveles:
#
#   1. Estatico. Sin argumentos. Solo lee sql/, js/output.js y
#      tests/fixtures/. Siempre corre. NO demuestra comportamiento.
#
#   2. Funcional. Con M1D_TEST_DB apuntando a una base LOCAL y
#      DESECHABLE por socket Unix, que ya tenga los objetos de
#      sql/ (035, 037) y los datos SINTETICOS del esqueleto de
#      tests/m1c_contrato_v1.sh (material 10000001 con dos
#      ubicaciones, 000123 como codigo antiguo, descripcion
#      "RETENEDOR 110X142X15"), con 038 YA APLICADA. Perfil de
#      prueba: UID 1111...; set m1c.uid simula la identidad en
#      el esqueleto local.
#      Con M1D_REVERT=1 ademas aplica sql/038_revert.sql y
#      comprueba que la base vuelve al estado 037.
#
# ESTADO DE ESTE GUION: el nivel 2 NO se ha ejecutado nunca. No
# habia base local desechable autorizada cuando se escribio. Sus
# aserciones son un plan reproducible, no evidencia.
#
# NUNCA apuntar M1D_TEST_DB a Supabase.
# ============================================================
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ"

for f in sql/037_contrato_elsa_v1.sql sql/038_contrato_elsa_v1_busqueda.sql \
         sql/038_revert.sql; do
  [ -f "$f" ] || { echo "ERROR: falta $f" >&2; exit 2; }
done

if [ -n "${M1D_TEST_DB:-}" ] && [[ "$M1D_TEST_DB" != *"host=/"* ]]; then
  echo "ERROR: M1D_TEST_DB debe ser una conexion por socket Unix (host=/...)." >&2
  exit 2
fi

python3 -I - <<'PYEOF'
import json, os, re, subprocess, sys

fallos = 0
def ok(cond, msg):
    global fallos
    print(("  ok    " if cond else "  FALLO ") + msg)
    if not cond:
        fallos += 1

def leer(p):
    return open(p, encoding="utf-8").read()

s37 = leer("sql/037_contrato_elsa_v1.sql")
s38 = leer("sql/038_contrato_elsa_v1_busqueda.sql")
rev = leer("sql/038_revert.sql")

def cuerpo(txt, nombre):
    m = re.search(r"FUNCTION public\." + re.escape(nombre)
                  + r"\b(.*?)\$function\$(.*?)\$function\$;", txt, re.S | re.I)
    return m.group(2) if m else None

def sin_comentarios(t):
    return re.sub(r"--[^\n]*", "", t)

def norm(t):
    return re.sub(r"\s+", " ", t).strip()

busq = cuerpo(s38, "elsa_v1_search_materials_by_text") or ""
busq_sc = sin_comentarios(busq)

print()
print("NIVEL 1 - ESTATICO")
print()
print("Firma y atributos")
ok(re.search(r"CREATE FUNCTION public\.elsa_v1_search_materials_by_text\(\s*"
             r"p_contract_version text,\s*p_query\s+text,\s*p_limit\s+integer DEFAULT 5\s*\)",
             s38) is not None, "firma (text, text, integer DEFAULT 5)")
ok(re.search(r"STABLE SECURITY DEFINER\s+SET search_path TO 'public'\s+AS", s38) is not None,
   "STABLE SECURITY DEFINER con search_path fijo")
ok("create or replace function public.elsa_v1_search" not in s38.lower(),
   "se crea con CREATE FUNCTION (falla si hay colision), no CREATE OR REPLACE")
ok("pg_proc" in s38 and "elsa_v1_search_materials_by_text" in s38.split("$guard$")[1],
   "guarda explicita contra colision de nombres")
ok(len(re.findall(r"^begin;", s38, re.M)) == 1 and s38.rstrip().endswith("commit;"),
   "aplicacion transaccional (begin ... commit)")

print()
print("Orden: acceso -> validacion -> inventario")
i_acc = busq_sc.find("es_usuario_activo()")
i_ver = busq_sc.find("p_contract_version is distinct from '1'")
i_qry = busq_sc.find("p_query is null")
i_lim = busq_sc.find("p_limit is null")
i_act = busq_sc.find("version_datos_activa()")
i_mot = busq_sc.find("consultar_materiales(")
ok(0 <= i_acc < i_ver < i_qry < i_lim < i_act < i_mot,
   "control de acceso, luego version/texto/limite, luego version activa, luego motor")
ok(busq_sc.count("errcode = '22023'") == 4, "cuatro validaciones con SQLSTATE 22023")
ok("char_length(v_query) < 2" in busq and "char_length(v_query) > 120" in busq,
   "texto recortado de 2 a 120 caracteres")
ok("p_limit < 1 or p_limit > 15" in busq and "p_limit is null" in busq,
   "limite entero 1-15, nulo invalido")
ok("INVALID_REQUEST" not in sin_comentarios(s38), "no introduce INVALID_REQUEST (D2)")
ok("'UNAVAILABLE'" not in busq, "el proveedor no emite UNAVAILABLE")
ok("'REJECTED'" in busq_sc[i_acc:i_ver], "REJECTED se emite antes de validar argumentos")

print()
print("Reutilizacion del motor, sin duplicarlo")
ok("public.consultar_materiales(v_query, p_limit, 0)" in busq_sc,
   "llama consultar_materiales(texto recortado, limite, 0): sin offset")
for p in (r"buscar_materiales", r"buscar_agrupado", r"similarity\s*\(", r"\blike\b",
          r"\bilike\b", r"inventario_materiales"):
    ok(not re.search(p, busq_sc, re.I), f"la RPC no usa {p} directamente")
ok("create or replace function public.consultar_materiales" not in s38.lower(),
   "038 no redefine consultar_materiales")
ok(not re.search(r"\b(insert|update|delete)\b\s", busq_sc, re.I),
   "sin escrituras: no registra feedback ni historial")

print()
print("Proyeccion: sin fuga del motor (D3)")
ok("'puntaje'" not in busq_sc and "->> 'puntaje'" not in busq_sc,
   "no proyecta el puntaje interno")
ok("'mensaje'" not in busq_sc and "'mostrados'" not in busq_sc and "'total'" not in busq_sc,
   "no proyecta mensajes libres ni conteos internos del motor")
ok(busq_sc.count("ubicaciones") == 1 and "t.r -> 'ubicaciones'" in busq_sc,
   "ubicaciones solo se usa para contar (location_count), no se copia")
ok(not re.search(r"to_jsonb\s*\(|\|\|\s*v_engine|v_engine\s*\|\|", busq_sc),
   "no devuelve el JSON del motor integro")
for campo in ("'rank'", "'code'", "'descripcion'", "'unidad'", "'material_antiguo'",
              "'match_kind'", "'total_disponible'", "'total_comprometido'",
              "'dado_de_baja'", "'location_count'", "'requires_confirmation'"):
    ok(campo in busq_sc, f"candidato incluye {campo}")
ok("'requires_confirmation', 'lookup_material_by_code'" in busq_sc,
   "requires_confirmation = lookup_material_by_code")
ok("t.r ->> 'material'" in busq_sc, "code se toma como texto (->>): ceros iniciales intactos")
ok(not re.search(r"::\s*(numeric|integer|bigint|int)\b", busq.split("-- 5)")[1].split("return jsonb_build_object")[0]),
   "la proyeccion de candidatos no convierte tipos")
for r_ in ("'total_disponible'", "'total_comprometido'", "'dado_de_baja'"):
    m = re.search(re.escape(r_) + r",\s*jsonb_build_object\((.*?)\)", busq_sc, re.S)
    blo = m.group(1) if m else ""
    ok("'rule_reference'" in blo and "'rule_verifiable', false" in blo,
       f"{r_}: rule_reference y rule_verifiable false")
ok("'RN-030'" in busq_sc and "'RN-034'" in busq_sc, "reglas RN-030 y RN-034 declaradas")

print()
print("Origen: traduccion cerrada y no factual")
for o, e in (("codigo", "CODE_FIELD"), ("codigo antiguo", "OLD_CODE_FIELD"),
             ("referencia", "REFERENCE"), ("medida", "MEASURE"),
             ("descripcion aproximada", "DESCRIPTION_APPROX"),
             ("descripcion", "DESCRIPTION")):
    ok(f"when '{o}'" in busq_sc and f"'{e}'" in busq_sc, f"origen '{o}' -> {e}")
ok("else 'OTHER_MATCH'" in busq_sc, "origen desconocido -> OTHER_MATCH (cerrado)")
ok("EXACT_MATERIAL_CODE" not in s38 and "OLD_MATERIAL_CODE" not in s38,
   "nunca emite el vocabulario del lookup exacto")
ok("'match_origin'" not in busq_sc and "'attribution'" not in busq_sc,
   "sin atribucion factual para busqueda textual")

print()
print("Forma de respuesta")
ok(busq_sc.count("'contract_version', '1'") == 3 and "'contract_version', 1" not in busq_sc,
   "contract_version cadena '1' en las tres salidas")
ok(busq_sc.count("'candidates',       jsonb_build_array()") == 2,
   "REJECTED y NO_ACTIVE_INVENTORY: candidates []")
ok(busq_sc.count("'search',           null") == 2, "no OK: search null")
ok(busq_sc.count("'inventory',        null") == 2 and busq_sc.count("'coverage',         null") == 2,
   "no OK: sin payload de inventario ni cobertura")
for c in ("'query'", "'applied_limit'", "'has_more'", "'confidence_level'",
          "'identification',   'NOT_AUTHORITATIVE'", "'absence'",
          "'reason',        'NOT_RETURNED_BY_SOURCE'", "'authoritative', false", "'basis'"):
    ok(c in busq_sc, f"search incluye {c}")
ok("_elsa_v1_inventory(v_version_id)" in busq_sc and "_elsa_v1_coverage()" in busq_sc,
   "inventory y coverage con la forma completa de V1 (helpers de 037)")
ok("version_datos_activa() is distinct from v_version_id" in busq_sc,
   "comprueba que la version activa no cambio durante la consulta")
ok("when jsonb_array_length(v_candidates) > 0 then null" in busq_sc,
   "absence null si hay candidatos")

print()
print("Descriptor ampliado")
d38 = cuerpo(s38, "elsa_v1_get_contract_descriptor") or ""
d37 = cuerpo(s37, "elsa_v1_get_contract_descriptor") or ""
n38 = re.findall(r"'name',\s*'([a-z_]+)'", d38)
ok(n38 == ["lookup_material_by_code", "get_inventory_status",
           "get_contract_descriptor", "search_materials_by_text"],
   f"cuatro operaciones, las tres originales en su orden (halladas: {n38})")
ok("'/rest/v1/rpc/elsa_v1_search_materials_by_text'" in d38, "enlace de transporte de la nueva")
ok("'unsupported_fields', jsonb_build_array('inventory.extracted_at')" in d38,
   "unsupported_fields sin cambios")
ok("'available'" not in d38 and "'1.1'" not in s38 and "'1.0'" not in s38,
   "sin 'available' ni version 1.1/1.0 (D1)")
b37 = re.search(r"jsonb_build_object\(\s*'name',\s*'lookup_material_by_code'.*?'get_contract_descriptor'.*?\)",
                d37, re.S)
ok(b37 is not None and norm(b37.group(0)) in norm(d38),
   "el texto de las tres operaciones originales se conserva idéntico")
ok(s38.count("CREATE OR REPLACE FUNCTION") == 1, "solo se reemplaza una funcion existente (el descriptor)")

print()
print("Permisos")
f = "public.elsa_v1_search_materials_by_text(text, text, integer)"
for rol in ("public", "anon", "service_role"):
    ok(f"revoke all on function {f} from {rol};" in s38, f"REVOKE a {rol}")
ok(f"grant execute on function {f} to authenticated;" in s38, "EXECUTE para authenticated")
limpio = sin_comentarios(re.sub(r"\$function\$.*?\$function\$", "$$", s38, flags=re.S))
limpio = re.sub(r"\$guard\$.*?\$guard\$", "$$", limpio, flags=re.S)
grants = re.findall(r"\bgrant\b[^;]*;", limpio, re.I)
ok(len(grants) == 1 and grants[0].lower().rstrip(";").endswith(" to authenticated"),
   f"un solo GRANT, a authenticated (hay {len(grants)})")
ok(not re.search(r"grant[^;]*(_elsa_v1_inventory|_elsa_v1_coverage|consultar_materiales)", limpio, re.I),
   "sin grants sobre helpers ni sobre el motor")
ok(not re.search(r"\bgrant\b[^;]*\bto\s+(anon|public|service_role)\b", limpio, re.I),
   "ningun GRANT a anon, public o service_role")
for prohibido in (r"alter\s+default\s+privileges", r"alter\s+role", r"alter\s+table",
                  r"\bpolicy\b", r"\bdrop\b", r"\bcascade\b", r"create\s+table"):
    ok(not re.search(prohibido, limpio, re.I), f"038 sin '{prohibido}'")
ok(not re.search(r"revoke[^;]*\bauthenticated\b", limpio, re.I),
   "no se revoca nada a authenticated (preserva el ACL del descriptor)")

print()
print("Reversion")
ok(norm(rev).count("drop function public.elsa_v1_search_materials_by_text(text, text, integer);") == 1,
   "elimina exactamente la nueva RPC, con firma exacta")
ok(not re.search(r"cascade", rev, re.I), "sin CASCADE")
drev = cuerpo(rev, "elsa_v1_get_contract_descriptor") or ""
ok(drev != "" and norm(drev) == norm(d37),
   "el descriptor restaurado es identico, texto a texto, al de 037")
for rol in ("public", "anon", "service_role"):
    ok(f"revoke all on function public.elsa_v1_get_contract_descriptor() from {rol};" in rev,
       f"reafirma ACL 037: REVOKE a {rol}")
ok("grant execute on function public.elsa_v1_get_contract_descriptor() to authenticated;" in rev,
   "reafirma ACL 037: EXECUTE a authenticated")
ok(rev.count("begin;") == 1 and rev.rstrip().endswith("commit;"), "reversion transaccional")

print()
print("Alcance intacto")
for p in ("sql/035_funciones_consulta.sql", "sql/037_contrato_elsa_v1.sql"):
    r = subprocess.run(["git", "diff", "--quiet", "HEAD", "--", p])
    ok(r.returncode == 0, f"{p} sin cambios respecto de HEAD")
ok("| 038 | contrato_elsa_v1_busqueda |" in leer("sql/README.md"), "sql/README.md ordena 038")
out = leer("js/output.js")
ok("ocho columnas" in out and "nueve columnas" not in out, "D4: comentario de output.js dice ocho columnas")
ok(len(re.findall(r"'[^']+',?\s*\n", out.split("ENCABEZADOS_SAP = [")[1].split("];")[0])) == 8,
   "ENCABEZADOS_SAP sigue con ocho columnas (logica intacta)")
ok(len(s38.encode()) > 0 and not re.search(
    r"(sb_secret|service_role_key|eyJ[A-Za-z0-9_-]{10,}|postgres(ql)?://|password\s*=|\.supabase\.co)",
    s38 + rev, re.I), "sin secretos en 038 ni en la reversion")

print()
print("Fixtures para el consumidor")
fx = json.load(open("tests/fixtures/c02_consumidor.json", encoding="utf-8"))
p0, p1 = fx["parser"]
ok(p0["items"][0]["cantidad"] == 4 and p0["p_query_a_enviar"] == "rodamientos 6205 SKF",
   "«cuatro rodamientos 6205 SKF»: cantidad 4, solo el texto del item a la busqueda")
ok(p1["items"][0]["texto"] == "llave 1/2" and p1["items"][0]["cantidadAsumida"] is True
   and p1["items"][0]["cantidad"] == 1, "«llave 1/2»: medida intacta, cantidad asumida (RN-004)")
t = fx["salida_sap"]["tsv"]
cols = t.split("\t")
ok(len(cols) == 8 and t.count("\t") == 7 and "\n" not in t, "TSV: ocho columnas, siete tabuladores, sin encabezados")
ok(cols[4] == "L" and cols[5] == "", "TSV: T=L, S vacio")
ok(cols[0] == "10000001" and cols[6] == "A000" and cols[7] == "P000",
   "TSV: codigo como cadena; almacen y centro de la ubicacion confirmada")

# ---------------------------------------------------------------
conn = os.environ.get("M1D_TEST_DB", "")
if not conn:
    print()
    print("M1D_TEST_DB NO PROPORCIONADO: nivel 2 (funcional) NO EJECUTADO.")
    print("Sin base local desechable autorizada no hay evidencia dinamica de")
    print("busqueda, ACL, regresion ni reversion.")
else:
    print()
    print("NIVEL 2 - FUNCIONAL (base local desechable; NUNCA ejecutado a la fecha de escritura)")
    print()

    def psql(q, uid=True):
        pre = "set m1c.uid='11111111-1111-1111-1111-111111111111'; " if uid else ""
        r = subprocess.run(["psql", "-tA", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose",
                            conn, "-c", pre + q],
                           capture_output=True, text=True)
        if r.returncode != 0:
            return None, r.stderr.strip()
        l = [x for x in r.stdout.split("\n") if x != "SET"]
        while len(l) > 1 and l[-1] == "":
            l.pop()
        return (l[-1] if l else ""), None

    def busca(q, lim="5", ver="'1'", uid=True):
        qq = "null" if q is None else "'" + q.replace("'", "''") + "'"
        return f"public.elsa_v1_search_materials_by_text({ver}, {qq}, {lim})"

    v, e = psql("select 1")
    ok(e is None, "conexion a la base de prueba")
    if e is None:
        def js(expr, **k):
            return psql("select " + expr, **k)

        v, _ = js(busca("retenedor 110x142x15") + "->>'call_status'")
        ok(v == "OK", "usuario activo: call_status OK")
        v, _ = js(busca("retenedor 110x142x15") + "->'search'->>'identification'")
        ok(v == "NOT_AUTHORITATIVE", "identification NOT_AUTHORITATIVE")
        v, _ = js("jsonb_typeof(" + busca("retenedor 110x142x15") + "->'candidates')")
        ok(v == "array", "candidates es arreglo")
        v, _ = js(busca("retenedor 110x142x15") + "#>>'{candidates,0,requires_confirmation}'")
        ok(v == "lookup_material_by_code", "requires_confirmation presente")
        v, _ = js("(" + busca("retenedor 110x142x15") + "#>>'{candidates,0,rank}')::int")
        ok(v == "1", "rank empieza en 1")
        v, _ = js(busca("retenedor 110x142x15") + "::text ~ '(puntaje|mensaje|EXACT_MATERIAL_CODE)'")
        ok(v == "f", "la respuesta no contiene puntaje, mensaje ni EXACT_MATERIAL_CODE")
        v, _ = js("(" + busca("retenedor 110x142x15") + "->'inventory') = public.elsa_v1_get_inventory_status('1')->'inventory'")
        ok(v == "t", "inventory coincide con get_inventory_status (misma version)")
        v, _ = js("(" + busca("retenedor 110x142x15") + "->'coverage'->>'state')")
        ok(v == "UNKNOWN", "coverage UNKNOWN: nunca completa")
        v, _ = js("(" + busca("10000001") + "#>>'{candidates,0,code}')")
        ok(v == "10000001", "codigo devuelto como cadena")
        v, _ = js("(" + busca("zzzqqqxxx sin sentido") + "->'search'->'absence'->>'authoritative')")
        ok(v == "false", "ninguno: ausencia no autoritativa")
        v, _ = js("jsonb_array_length(" + busca("zzzqqqxxx sin sentido") + "->'candidates')")
        ok(v == "0", "ninguno: candidates vacio")
        v, _ = js("(" + busca("10000001") + "#>>'{candidates,0,location_count}')")
        ok(v == "2", "varias ubicaciones: location_count = 2")
        v, _ = js("(" + busca("retenedor 110x142x15", lim="1") + "->'search'->>'applied_limit')")
        ok(v == "1", "limite 1 valido")
        v, _ = js("(" + busca("retenedor", lim="15") + "->'search'->>'applied_limit')")
        ok(v == "15", "limite 15 valido")

        # Invalidos: error 22023, sin datos
        for etiqueta, expr in (("limite 0", busca("retenedor", lim="0")),
                               ("limite 16", busca("retenedor", lim="16")),
                               ("limite -1", busca("retenedor", lim="-1")),
                               ("limite nulo", busca("retenedor", lim="null")),
                               ("texto nulo", busca(None)),
                               ("texto corto", busca("a")),
                               ("texto de solo espacios", busca("   ")),
                               ("texto largo", busca("x" * 121)),
                               ("version invalida", busca("retenedor", ver="'2'")),
                               ("version nula", busca("retenedor", ver="null"))):
            v, e = js(expr)
            ok(v is None and e is not None and "22023" in e,
               f"{etiqueta}: rechazado con SQLSTATE 22023")
        print("  nota  HTTP 400 de PostgREST: no probado (no hay PostgREST local)")

        # Acceso: sin identidad -> REJECTED, sin datos
        v, _ = js(busca("retenedor 110x142x15") + "->>'call_status'", uid=False)
        ok(v == "REJECTED", "sin identidad valida: REJECTED")
        v, _ = js("jsonb_array_length(" + busca("retenedor 110x142x15") + "->'candidates')", uid=False)
        ok(v == "0", "REJECTED: sin candidatos")
        v, _ = js(busca("retenedor", lim="0") + "->>'call_status'", uid=False)
        ok(v == "REJECTED", "no autorizado con argumento invalido: REJECTED (acceso antes que validacion)")

        # Regresion del lookup y del descriptor ampliado
        v, _ = js("public.elsa_v1_lookup_material_by_code('1','RETENEDOR 110X142X15')->'results'->0->>'outcome'")
        ok(v == "NOT_RETURNED", "lookup: la descripcion no devuelve coincidencia por similitud")
        v, _ = js("public.elsa_v1_lookup_material_by_code('1','10000001')->'results'->0->'match'->>'match_origin'")
        ok(v == "EXACT_MATERIAL_CODE", "lookup: codigo exacto sigue siendo EXACT_MATERIAL_CODE")
        v, _ = js("string_agg(o->>'name', ',') from jsonb_array_elements(public.elsa_v1_get_contract_descriptor()->'operations') o")
        ok(v == "lookup_material_by_code,get_inventory_status,get_contract_descriptor,search_materials_by_text",
           "descriptor ampliado: cuatro operaciones")

        # ACL efectiva
        regp = "public.elsa_v1_search_materials_by_text(text,text,integer)"
        v, _ = psql("select count(*) from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a "
                    f"where p.oid = to_regprocedure('{regp}') and a.grantee = 0 and a.privilege_type = 'EXECUTE'")
        ok(v == "0", "PUBLIC sin EXECUTE")
        for rol in ("anon", "authenticated", "service_role"):
            ex, _ = psql(f"select to_regrole('{rol}') is not null")
            if ex != "t":
                print(f"  omit  rol {rol} no existe en la base local"); continue
            v, _ = psql(f"select has_function_privilege('{rol}', to_regprocedure('{regp}'), 'EXECUTE')")
            ok(v == ("t" if rol == "authenticated" else "f"), f"{rol}: EXECUTE = {v}")

        if os.environ.get("M1D_REVERT") == "1":
            print()
            print("Reversion (aplica sql/038_revert.sql en la base local)")
            r = subprocess.run(["psql", "-v", "ON_ERROR_STOP=1", conn, "-f", "sql/038_revert.sql"],
                               capture_output=True, text=True)
            ok(r.returncode == 0, "038_revert.sql aplica sin error")
            v, _ = psql("select to_regprocedure('public.elsa_v1_search_materials_by_text(text,text,integer)') is null")
            ok(v == "t", "la RPC de busqueda ya no existe")
            v, _ = psql("select string_agg(o->>'name', ',') from jsonb_array_elements(public.elsa_v1_get_contract_descriptor()->'operations') o")
            ok(v == "lookup_material_by_code,get_inventory_status,get_contract_descriptor",
               "descriptor restaurado a tres operaciones")
            v, _ = psql("select has_function_privilege('authenticated', 'public.elsa_v1_get_contract_descriptor()', 'EXECUTE')")
            ok(v == "t", "ACL del descriptor restaurado: authenticated con EXECUTE")
            v, _ = psql("select has_function_privilege('anon', 'public.elsa_v1_get_contract_descriptor()', 'EXECUTE')")
            ok(v == "f", "ACL del descriptor restaurado: anon sin EXECUTE")
            print("  nota  repetir ahora M1C_ESTADO=037 tests/m1c_contrato_v1.sh con la misma base")

print()
if fallos:
    print(f"RESULTADO: {fallos} FALLO(S)")
    sys.exit(1)
print("RESULTADO (nivel 1): todo ok" + ("" if conn else " | nivel 2 NO EJECUTADO"))
PYEOF
