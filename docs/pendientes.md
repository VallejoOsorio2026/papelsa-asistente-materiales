# Pendientes abiertos

Ninguno se cierra sin confirmación explícita del responsable del proyecto.

| ID | Descripción | Estado | Se resuelve en |
|---|---|---|---|
| PENDIENTE-002 | Almacén físico del Corrugador. La muestra de 500 filas respalda el valor asumido: 124 filas cruzan ese centro con ese almacén, sin excepciones. Falta confirmación formal antes de darlo por validado. | Abierto · con evidencia | Confirmación del responsable |
| PENDIENTE-006 | Variantes fonéticas de palabras extranjeras. **Medido el 2026-08-26 con el banco de pruebas:** `carft` ya funciona y encabeza correctamente con Cartulina Kraft; se convirtió en caso de control. Solo falla `craf`, y es peor de lo documentado: no aparece ni entre los 20 primeros, encabeza un sello mecánico sin relación. Contraste útil: `kra` y `carft` aciertan en el puesto 1 con la misma raíz. Causa probable: el algoritmo fonético colapsa consonantes distintas. |
| PENDIENTE-008 | Validación del pegado en SAP real. El bloque de ocho columnas separadas por tabulador (sin la columna TE, corregido el 2026-08-24) se verificó en Excel y las columnas caen correctamente. Falta comprobarlo en la pantalla de SAP. | Abierto | Cuando haya acceso a SAP |
| PENDIENTE-009 | El sustantivo principal no pesa más que los calificativos. **Medido el 2026-08-26:** el disco correcto está en posición 2, no perdido. La guarda para pulidora le gana por poco porque contiene las mismas palabras. Menos grave de lo que se creía, pero sigue siendo un fallo: el ingeniero ve primero lo que no busca. Idea a evaluar: dar más peso cuando la palabra coincide al inicio de la descripción. **No se implementa sin medir todo el banco**: podría mejorar este caso y empeorar otros. | Abierto | Banco de pruebas |
| PENDIENTE-013 | Verificar la equivalencia «aisi = varilla roscada» antes de integrarla al diccionario. AISI es un instituto de normas de acero (AISI 304, AISI 1045), no un tipo de pieza. Integrarla sin comprobar contaminaría la búsqueda de aceros. | Abierto | Confirmación del responsable |
| PENDIENTE-015 | El dominio `elsa-ai.link` está registrado a título personal y es hoy una dependencia del sistema: si caduca, los avisos dejan de enviarse sin aviso previo. Anotar la fecha de renovación y decidir si el proyecto crece hacia un dominio institucional. | Abierto | Renovación anual |
| PENDIENTE-016 | La abreviatura `AC` se pierde por longitud. `extraer_palabras()` descarta lo de menos de tres letras, así que en «AC Rsc» la búsqueda efectiva es solo `rsc` y el material correcto cae al puesto 7. La expansión de sinónimos añade `acero`, que no coincide porque el inventario escribe `AC`. **No corregir bajando el mínimo a dos letras sin medir**: metería `de`, `mm`, `un` y decenas de fragmentos en todas las búsquedas del catálogo. Alternativa a evaluar: permitir palabras de dos letras solo si están en el diccionario de abreviaturas. | Abierto | Banco de pruebas |
| PENDIENTE-019 | La exportación del 2026-09-10 salió sin el centro P210 (Bogotá): 11.505 filas menos, confirmado por conteo — los otros tres centros crecieron con normalidad. Se decidió mantener activa esa versión: los stocks de planta al día pesan más que la ausencia de una sede remota, y un dato desactualizado engaña más que uno ausente. **Consecuencia mientras siga abierto: un material que solo exista en Bogotá devuelve «no encontrado»**, en contra de RN-019. Se resuelve incluyendo P210 en la pantalla de selección de ZIAA al grabar el macro. | Abierto | Automatización de la extracción |
| PENDIENTE-020 | Orden de trabajo: 7 u 8 dígitos. En producción el comentario de `solicitudes_materiales.orden_trabajo` dice «Siete digitos exactos», pero la restricción (`NOT VALID`) y `enviar_solicitud_materiales()` exigen **8**, y el mensaje al usuario también dice 8. El `024` histórico dejaba 7; el `036` registra el paso a 8. M1-B reproduce producción tal cual y **no decide cuál es la regla de negocio**. Mientras siga abierto, el comentario de la columna contradice lo que la base valida. `tests/m1b_equivalencia.sh` falla si alguien corrige uno de los dos lados sin decisión. | Abierto | Confirmación del responsable |
| PENDIENTE-021 | Permisos amplios recuperados en M1-B, versionados sin endurecer. Las seis funciones de M1-B tienen `EXECUTE` para `PUBLIC`, `anon`, `authenticated` y `service_role`, y cinco son `SECURITY DEFINER` (todas salvo `es_material_baja`). Cuatro de las cinco comprueban `es_usuario_activo()`; `mi_historial` no: solo filtra por `auth.uid()`. `jerga_planta`, `busquedas_sin_resultado` y `solicitudes_materiales` conceden todos los privilegios de tabla a `anon`, `authenticated` y `service_role`: la única barrera es RLS. La política `solicitudes_mat_actualizacion` tiene `WITH CHECK true`: quien puede actualizar una fila puede dejarla con cualquier valor, incluida otra área. Revisar juntos grants, `SECURITY DEFINER` y RLS; cualquier `REVOKE` debe versionarse y probarse contra `js/`. | Abierto | Bloque de endurecimiento |
| PENDIENTE-022 | `sql/` no reconstruye la base de principio a fin. Detectado al reproducir en local durante M1-B: (1) `002_schema.sql` tiene sin cerrar la cadena del comentario de `inventario_materiales.ubicacion`, así que no se crean las tablas de operación (`solicitudes`, `solicitud_items`, `feedback`, `candidatos`, `decisiones`, `configuracion`, `sinonimos`, `banco_pruebas`...); (2) `025_correo.sql` tiene un fragmento suelto de `cuerpo_correo_solicitud()` detrás de su `$function$;`; (3) `027_reintento_correo.sql` necesita pg_cron; (4) `016_materiales_baja.sql` contiene las funciones de inactividad, y `017` y `026` figuran en el README pero no existen; (5) `028` y `029` no están en la tabla de orden. M1-B no corrigió nada de esto: la prueba de reproducción corrige el `002` solo en memoria para poder medir. | Abierto | Bloque de reproducibilidad |
| PENDIENTE-023 | Registro de C02 (solo anotación, nada se resuelve aquí). (1) `docs/contrato-elsa-v1.md` se contradice: su encabezado dice «desplegado en producción el 2026-09-28» y el límite L1 dice «no está desplegada»; C02 no verificó producción. (2) 038 (búsqueda textual) está preparada en local y **no aplicada**; sus pruebas dinámicas y la reversión no se ejecutaron por falta de base local desechable. (3) La búsqueda hereda abiertos: PENDIENTE-021 (ACL amplio de `consultar_materiales`), el `p_contract_version` sin uso en el lookup legado y el lookup por código antiguo no determinista (`limit 1` sin orden). | Abierto | Bloque de verificación y bloque de endurecimiento |

## Cerrados

| ID | Descripción | Cerrado el | Resolución |
|---|---|---|---|
| PENDIENTE-001 | Semántica de la columna `XCentro` | 2026-08-12 | **No aplica.** Se confirmó que no es relevante para el propósito del asistente. La columna se carga por fidelidad al origen, pero el motor la ignora (ADR-009) |
| PENDIENTE-003 | Autorización para alojar el catálogo en la nube | 2026-08-11 | Autorización obtenida. El alcance quedó reducido a catálogo técnico con existencias y ubicación, sin costos ni consumos (ADR-005) |
| PENDIENTE-004 | Formato numérico mixto en el archivo de origen | 2026-08-12 | Resuelto mediante la unidad de medida. Si es de conteo, el valor se redondea a entero; si es continua, se conservan los decimales (RN-031). Los valores ambiguos desaparecen porque corresponden a artículos contables |
| PENDIENTE-005 | Códigos de almacén no documentados | 2026-08-12 | **No eran excepciones.** `P122`, `P123`, `P212`, `P213` son almacenes normales de cada centro. Apenas aparecían en la muestra de 500 filas |
| PENDIENTE-007 | Rendimiento con el inventario completo | 2026-08-12 | Resuelto con un prefiltro por índice trigram antes de aplicar la comparación costosa. De 8.520 ms a 864 ms |
| PENDIENTE-010 | La cola de reintento ignoraba el estado `sin_servicio` | 2026-08-26 | Resuelto. `correos_pendientes()` incluye ahora ambos estados. Se borraron además las solicitudes de prueba, para que no salieran todas de golpe al activar el correo |
| PENDIENTE-011 | `marcar_solicitud()` sin verificación de sesión | 2026-08-26 | Resuelto. Se añadió `es_usuario_activo()` al inicio, como en el resto de funciones `SECURITY DEFINER` |
| PENDIENTE-012 | Ratificar el alcance ampliado a contratistas | 2026-08-26 | Autorizado. Se confirmó el acceso de personal externo al catálogo técnico, en las mismas condiciones del piloto: solo lectura, sin costos ni consumos |
| PENDIENTE-014 | Paso a producción de las cuentas de solicitante | 2026-08-26 | Hecho. `Mecánicos Molino` y `FAISMON` pasaron al área `mantenimiento`. Verificado con envío controlado a los tres ingenieros, avisados previamente para que el remitente no cayera en spam |
| PENDIENTE-017 | Prefiltro de búsqueda (`LIMIT 600`) cortaba sin orden: con más de 600 candidatos, Postgres descartaba dos tercios al azar. | 2026-08-31 | Corregido: orden por conteo de coincidencias (refs, medidas, palabras). Validado: retenedor 110x142x15 → puesto 1 de 1.884; AC Rsc → puesto 42 de 4.231. Ambos sobreviven el corte; lo pendiente en cada uno es otro problema (vocabulario, PENDIENTE-016) |
| PENDIENTE-018 | Blancos en la columna `Ubicación`: ¿vacíos legítimos o supresión de repetidos en el reporte? | 2026-09-10 | **Vacíos legítimos.** El importador midió las repeticiones consecutivas del mismo valor: 13.615. La supresión tiene una firma inconfundible —un valor nunca aparece dos veces seguidas— y no se cumple. La proporción real es del 2,3 % (1.268 de 54.494), no del 17 % estimado: aquel cálculo en la hoja medía dónde terminaba el archivo, no cuántas celdas estaban vacías. Guardar el blanco como NULL es correcto y **no debe rellenarse hacia abajo**: una ubicación heredada de otro almacén mandaría al ingeniero a un estante equivocado |

## Incidencias conocidas

Registradas, sin acción prevista por ahora.

| Descripción | Severidad |
|---|---|
| Algunos códigos antiguos fueron convertidos en fecha por la hoja de cálculo antes de la exportación. Son irrecuperables. El filtro detecta el formato con hora; si la hoja exporta la fecha de otro modo, el valor pasa. Afecta solo a la búsqueda por código antiguo | Menor |
| Al recargar, la pantalla de acceso aparece un instante antes de restaurarse la sesión | Menor |
| La conexión de botones en el arranque no comprueba la existencia del elemento de forma uniforme | Menor |
| `expandir_consulta()` repite internamente la lógica de `expandir_jerga()` en lugar de llamarla. Funciona, pero si se cambia una y no la otra divergen en silencio | Menor |
| `clasificar_ubicacion()` recibe el parámetro `p_almacen` y no lo usa: clasifica solo por centro. Corregirlo exige `DROP FUNCTION` por cambio de firma | Menor |
| `iniciar_sesion_app()` devuelve el perfil sin `area` ni `recibe_solicitudes`, así que la aplicación los pide en una segunda llamada. Contradice el propósito de ADR-017 | Menor |
| El orden de ejecución de los guiones SQL no coincide con su numeración: `011_clave_ubicacion` debe ejecutarse antes que `008_importacion`. Documentado en `sql/README.md` | Menor |
| Las cuentas de solicitante son compartidas (`Mecánicos Molino`, `FAISMON`). Es deliberado: el personal de planta no tiene correo corporativo. La trazabilidad se sostiene porque el formulario exige el nombre completo en cada envío. Sin recuperación de contraseña: las direcciones no existen y el administrador debe restablecerlas | Menor |

## Mejoras futuras identificadas

No implementar si ponen en riesgo el piloto.

1. Integración directa con SAP
2. Eliminación del proceso de extracción de ~48 minutos
3. Información de materiales reservados y su liberación
4. Autenticación corporativa Microsoft
5. Integración conversacional con Teams
6. Mayor automatización del proceso en SAP
7. Búsqueda semántica
8. Modelo de lenguaje optimizado
9. Nuevos canales de consulta
10. Administración corporativa de usuarios y roles
11. 11. Reincorporación de columnas de costo y consumo (excluidas por ADR-005,
    hoy sustituido por ADR-025)
12. Recuperación de la columna de fecha de creación como criterio de desempate
13. Agente evaluador automático: un agente que use la aplicación publicada,
    ejecute el banco de pruebas y califique los resultados (nivel de confianza
    esperado frente al obtenido, posición del material correcto). Permitiría
    medir cada versión sin pruebas manuales y detectar regresiones antes de
    liberar
14. Capa de sinónimos validados y aprendizaje sugerido a partir del uso, para
    cubrir jerga local y variantes que ningún algoritmo puede deducir solo
15. Rediseño del frontend. Entre otros ajustes: hacer más notable la
    advertencia de material marcado para baja, hoy demasiado sutil
16. ~~La coincidencia exacta por código debería ganar siempre.~~
    **Resuelto.** Medido el 2026-08-26: al buscar `5824421` el código
    exacto encabeza. Se conserva como caso de control en el banco
17. Revisar el modelo de sesión si el sistema escala a terminales
    compartidos en planta. Hoy la sesión persiste por navegador y se
    comparte entre pestañas, decisión tomada para no añadir fricción al
    uso de madrugada. En un equipo compartido convendría sesión por
    pestaña o cierre automático por inactividad
18. Vista previa por rol para el administrador: un selector que muestre qué
    paneles ve cada rol, sin cambiar de identidad. Útil para revisar la
    interfaz. **No sirve para auditar permisos**: la consulta seguiría
    haciéndose con credenciales de administrador. Para verificar que un rol
    no ve lo que no debe, hay que iniciar sesión con esa cuenta
19. Permitir que el solicitante elija el área de destino. Hoy la solicitud
    va siempre al área del perfil, así que un material eléctrico pedido por
    un mecánico llega a mantenimiento y se deriva a mano. Decisión tomada a
    conciencia: obliga menos al mecánico, que no debería clasificar el
    material antes de buscarlo
    20. Reincorporar `Tipo Material` y `Grupo Articulo` si se aborda un filtro
    por familia de material en el ranking (excluidas por ADR-025)
21. Uso de la columna `Ubicación` para funciones específicas del área de
    Almacén
