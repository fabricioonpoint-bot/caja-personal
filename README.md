# Caja Personal

Control de ingresos y gastos personales, con cuenta propia para cada usuario. Funciona en computadora y en teléfono (pensado para iPhone 15 Pro Max).

## Qué hace

- Registro e inicio de sesión con correo y contraseña. Cada usuario ve solo sus movimientos.
- Contraseña segura al crear la cuenta: 8 caracteres o más con letras y números (lo exige también Supabase), se escribe dos veces y muestra su fuerza. Se guarda cifrada; nadie puede verla.
- **Registro de cuentas en Google Sheets:** la hoja "Caja Personal – Registro de cuentas" importa sola (`IMPORTDATA`) nombre, correo, fechas, movimientos y saldo de cada cuenta, sin contraseñas. Usa la función web `cuentas-hoja`, protegida con una clave que va en la celda B1.
- **Resumen:** saldo disponible, entradas, salidas, gasto real (sin transferencias a la propia cuenta ni efectivo para uno mismo), gastos por categoría, entradas por origen y comparación mensual de entradas vs. salidas.
- **Compartir mi cuenta:** el dueño da acceso a otra persona por su correo (solo ver, o ver y registrar) y puede quitarlo cuando quiera. Quien recibe el acceso elige la cuenta en "Viendo la cuenta de".
- **Quién registró:** cada movimiento guarda quién lo registró (`registrado_por`, `registrado_nombre`) y por dónde (web, atajo, hoja).
- **Movimientos:** lista completa con filtros por tipo, categoría, mes y búsqueda.
- **Nuevo movimiento:** tipo, monto, categoría, subcategoría, descripción, persona, medio y fecha (automática).
- **Modelo administrado:** el administrador crea cada cuenta desde la sección **Cuentas** con el nombre, correo y contraseña que le entrega a la persona. No hay registro público.
- **Hoja de Google por persona, en doble vía:** se copia la "Caja Personal – Plantilla", se conecta con la clave de hoja de esa persona, y lo que se escribe o corrige en la hoja pasa al instante a la plataforma, y lo que se registra, borra o cambia en la plataforma aparece en la hoja en menos de un minuto. La hoja muestra también **Registrado por**, **Registrado el** y **Última modificación** (fecha y quién: una persona o "Hoja de cálculo"). El script está en `google-sheets/CajaPersonal.gs`; en una hoja ya conectada, se actualiza con el menú **Caja Personal → Actualizar la conexión a la versión nueva**.
- **Control general (hoja completa de finanzas):** una cuenta puede sincronizar en doble vía con la pestaña MOVIMIENTOS de la hoja "Control general de gastos personales" (auto, ventas, gastos personales, tarjetas, préstamos). La plataforma muestra la **caja personal** con la misma regla de la hoja: auto (ingresos − gastos) + utilidad de ventas + otros ingresos − gastos personales; los abonos a tarjetas, cuotas de deuda y préstamos se registran pero no cuentan. Desde la plataforma se puede registrar, **editar** y eliminar cualquier movimiento, con su ámbito, estado, cuenta, costo y nota. El script está en `google-sheets/ControlGeneral.gs` (ver "Conectar la hoja de control general").
- **Panel por actividades:** cada cuenta tiene sus actividades (Taxi, Ventas, Obra y siempre Personal). El resumen muestra una tarjeta por actividad con su resultado del mes (Taxi: días trabajados, promedio por día y plataformas; Ventas: vendido, costo, utilidad y margen; Personal: otros ingresos, gastos y presupuesto) y la caja personal como suma. Las actividades salen de `plantillas_usuario` (se eligen al crear la cuenta) y del ámbito de cada movimiento (Auto → Taxi, Ventas/Negocio → Ventas, Obra → Obra, el resto → Personal). "Ver con datos de ejemplo" muestra una taxista que también vende ropa.
- **Presupuesto y pagos fijos desde la hoja:** el conector envía la pestaña PRESUPUESTO (límites por grupo y mes, y qué categoría va a cada grupo) y PAGOS FIJOS (servicios FIJO-…) a `cuenta_config`. La web muestra el semáforo del mes (verde ≤ 80 %, amarillo ≤ 100 %, rojo) y qué fijos están pagados, pendientes o vencidos (un fijo está pagado si hay un gasto con su `ID recurrente`).
- **Siempre al día:** la web consulta `estado_cuenta` cada 45 s y recarga sola cuando algo cambió (hoja, atajo u otra persona). Arriba del resumen avisa si la hoja está sincronizada, desde cuándo no sincroniza, o si faltan filas con error.
- **Atajo iPhone:** cada usuario genera una clave personal y arma el atajo "Gastos e Ingresos" siguiendo los pasos de la pantalla. El atajo guarda directo en su cuenta (origen `atajo`) y responde con el saldo.

## Estructura

```
index.html                          La plataforma completa (HTML, CSS y JS en un archivo)
supabase/migrations/*.sql           Tablas, seguridad por usuario, atajo, hojas y administración
supabase/functions/admin            Crear cuentas, cambiar contraseñas, claves de hoja (solo administrador)
supabase/functions/cuentas-hoja     Registro de cuentas en CSV para Google Sheets
google-sheets/CajaPersonal.gs       Script de la hoja plantilla (sincronización en doble vía)
google-sheets/ControlGeneral.gs     Script para la hoja "Control general de gastos personales" (pestaña MOVIMIENTOS)
```

## Base de datos (Supabase)

Proyecto `control-finanzas` (región sa-east-1).

| Tabla | Contenido |
|---|---|
| `movimientos` | fecha, tipo (Ingreso/Gasto), categoría, subcategoría, descripción, persona, medio, monto, origen (web, atajo, foto, importado) |
| `categorias` | categorías de cada usuario; se crean automáticamente al registrarse |
| `claves_atajo` | una clave por usuario para el atajo de iPhone; solo se guarda su hash (sha256) |
| `accesos` | a quién le compartió cada dueño su cuenta (correo) y si puede registrar |
| `movimientos_eliminados` | copia de respaldo de cada movimiento eliminado: qué era, quién lo borró y cuándo (solo lo ve el dueño) |

Las tablas tienen Row Level Security: cada usuario solo puede leer y modificar sus propias filas, más las cuentas que otra persona le compartió en `accesos` (ver; registrar si tiene permiso; borrar solo lo que registró).

### Funciones para el atajo

| Función | Quién la llama | Qué hace |
|---|---|---|
| `generar_clave_atajo()` | la web, con sesión iniciada | crea o reemplaza la clave y la devuelve una sola vez |
| `categorias_atajo(p_clave, p_tipo)` | el atajo | lista las categorías del usuario para el menú |
| `registrar_atajo(p_clave, p_tipo, p_monto, p_categoria, p_descripcion, p_persona, p_medio, p_fecha)` | el atajo | guarda el movimiento y devuelve `{ mensaje, saldo }` |

Las dos últimas se pueden llamar sin iniciar sesión (`POST /rest/v1/rpc/...` con el encabezado `apikey`), pero solo funcionan con una clave válida y solo escriben en la cuenta de su dueño. El aviso de Supabase "Public Can Execute SECURITY DEFINER Function" sobre ellas es esperado.

La clave que aparece en `index.html` es la clave pública (anon) de Supabase. Es seguro publicarla porque el acceso a los datos lo controla Row Level Security.

## Conectar la hoja de control general

1. En la hoja: **Extensiones → Apps Script**, crea un archivo `ControlGeneral` y pega `google-sheets/ControlGeneral.gs`. Las funciones empiezan con `cp` para no chocar con los otros scripts de la hoja.
2. Ejecuta una vez `cpInstalar` y acepta los permisos. Recarga la hoja: aparece el menú **Caja Personal**.
3. En la plataforma, como administrador: **Cuentas → Clave de hoja** de la persona. Cópiala.
4. En la hoja: **Caja Personal → Conectar con la plataforma…** y pega la clave.

Cómo funciona:

- Cada movimiento se empareja por su **ID** (columna A). Los creados en la plataforma llevan `CP-…`; las filas escritas a mano sin ID reciben `HOJA-…`.
- El script solo escribe en las columnas de datos de MOVIMIENTOS. No toca las columnas con fórmulas ni las demás pestañas (inventario, ventas, tarjetas siguen en la hoja).
- Hoja → plataforma: al editar, y cada minuto. Plataforma → hoja: cada minuto. Si una fila queda incompleta, el motivo aparece como nota en la celda del ID.
- Primera conexión: gana la hoja, salvo lo que se cambió o eliminó directamente en la plataforma.
- Borrar una fila en la hoja la elimina en la plataforma (queda copia en `movimientos_eliminados`). Si desaparecen más de 20 filas de golpe, no se borra nada.
- La pestaña oculta `_CP_SYNC` guarda la huella de lo ya sincronizado; no hay que tocarla.

Versión 2 del conector: además envía PRESUPUESTO y PAGOS FIJOS (`cg_config`) cuando cambian, y al abrir la hoja reinstala sus disparadores si se perdieron. Para actualizar una hoja ya conectada basta con reemplazar el código de `ControlGeneral` y recargar la hoja.

El conector tiene dos ganchos opcionales para otros scripts de la misma hoja: `cpAlRecibir(tipo, ref)` por cada fila que llega o se quita desde la plataforma, y `cpDespuesDeRecibir(res)` al terminar si llegó algo. Si no existen, no pasa nada.

### Apuntes del auto en doble vía (hoja de Fabricio)

`google-sheets/AutoDobleVia.gs` va en el proyecto de la hoja de control general de Fabricio, junto a su `Código.gs` (que ya llevaba "Apuntes de ingresos y gastos de Auto" → MOVIMIENTOS como filas `AP-AUTO-2026MMDD-I1…I4 / G1…G7`, una por celda). Agrega el camino de vuelta:

- Un ingreso o gasto del taxi registrado en la plataforma (o escrito a mano en MOVIMIENTOS con ámbito Auto, agosto–diciembre 2026) se suma en su celda de la pestaña del mes en los apuntes: ID/InDrive → ID, UBER, CAB/Cabify, el resto → Otros ingresos (con el nombre en Notas); Combustible → Gasolina, Mecánico, Arreglos → Mantenimiento, Lavado, Cochera → Parqueo, Seguro, el resto → Otros gastos. Km y horas se suman al día. La fila original se quita y `sincronizarAuto` la vuelve a crear como `AP-AUTO-…`, así no se cuenta dos veces. RESUMEN AUTO y BASE ANUAL AUTO se actualizan con sus fórmulas.
- Si en la plataforma se cambia el monto de una fila `AP-AUTO-…` o se borra, la celda toma ese monto o se vacía.
- Corre dentro de `sincronizarAuto` (cada 5 minutos y al editar los apuntes) y también apenas el conector recibe algo de la plataforma.

Lo que entra por el atajo en una cuenta de control general toma el ámbito de su categoría (categorías de la cuenta o, si no, el ámbito más usado con esa categoría): un ingreso "UBER" va a Auto, no a Personal.

Campos de `movimientos` para estas cuentas: `movimiento`, `tipo_gasto`, `ambito`, `estado`, `cuenta`, `necesidad`, `costo`, `envio`, `es_prueba`, `ref_hoja` (ID de la hoja), `extra` (columnas de apoyo), `cambio_via` y `efecto_caja` (calculado). Funciones de la hoja: `cg_identidad`, `cg_todo`, `cg_cambios`, `cg_guardar`.

## Publicar

1. Sube la carpeta a Netlify, Vercel o GitHub Pages.
2. En Supabase, en **Authentication → URL Configuration**, pon la dirección publicada en **Site URL** para que el correo de confirmación funcione.
3. En el iPhone, abre la dirección en Safari y toca **Compartir → Agregar a inicio**.

## Próximos pasos

- Registro desde foto de recibo (origen `foto`).


## Registro de clientes y elección de uso (23/11/2026)

Cualquier persona crea su cuenta desde la página de inicio, en dos pasos:

1. **¿Para qué usarás tu caja?** Taxista, Maestro de obra y/o Vendedor. Personal va incluida siempre.
2. **Tus datos:** nombre, correo y contraseña. Lo elegido viaja en los datos del registro (`usos`).

Al entrar por primera vez, la web aplica esas plantillas con `aplicar_plantilla` y muestra la bienvenida (registrar el primer movimiento, el atajo y el resumen). Si la cuenta no tiene actividades ni movimientos y no eligió nada, la web le pregunta "¿Para qué usarás tu caja?" antes de abrir el resumen. Las cuentas con historial y sin plantillas no cambian.

Después, en **Resumen → Mis actividades**, la persona agrega o quita actividades. Quitar una usa `quitar_plantilla`: desactiva la actividad y deja sus movimientos y categorías.

El administrador sigue pudiendo crear cuentas en **Cuentas**. Migración: `supabase/migrations/20261123120000_registro_con_uso.sql`.

## Paneles de Taxista y Maestro de obra (23/11/2026)

**Taxi** (menú Taxi, visible si la cuenta tiene la actividad Taxista)
- *Registrar jornada*: un monto por aplicativo, km, horas, combustible y otro gasto del carro. Crea un ingreso por app; km y horas van en el primero (`extra["Km recorridos"]`, `extra.Horas`), igual que los apuntes que ya existían.
- Panel del mes: utilidad, ingresos, gastos del carro, días trabajados, horas (S/ por hora) y km (S/ por km), ingresos por app (ID/UBER/CAB se agrupan como InDrive/Uber/Cabify), gastos por categoría y tabla de jornadas.
- Calendario con semáforo por día: verde si entró la meta (por defecto S/ 230, se cambia en la misma pantalla), ámbar desde el 70 %, rojo por debajo.

**Obras** (menú Obras, visible con la actividad Maestro de obra)
- Tablero de todas las obras: contratado, cobrado, por cobrar, gastado, utilidad proyectada y horas.
- Cada obra: precio final, cobros y gastos (movimientos con ámbito Obra y `extra.obra_id`), "te queda" = precio − gastado y utilidad proyectada = precio − gastado − lo que falta gastar según presupuesto; tiempo en días y horas.
- Presupuesto por metrado con la calculadora de la hoja "Calculadora maestro de obra": mano de obra (jornal × cuadrilla ÷ rendimiento + comida, pasaje y otros), gastos operativos, materiales con desperdicio, gastos generales, utilidad, IGV opcional y anticipo. Modalidad solo mano de obra o con materiales; partida libre con precio propio.
- Mis precios: jornales, tarifa propia por partida, precio de cada material y datos para el PDF.
- PDF A4: presupuesto con condiciones y firmas, requerimiento de materiales y, opcional, análisis de costos.
- Bitácora: jornadas y avances con horas y personas, notas y preguntas (pendiente o resuelta).

Tablas: `obras`, `obra_registros`, `precios_maestro` (migración `20261123170000_obras_y_presupuestos.sql`).

## Registro de usuarios, perfil y marca (23/11/2026)

**Registro en la web (2 pasos):** 1) uso (Taxista, Maestro de obra, Vendedor; Personal siempre), 2) nombre, edad (14+), celular, correo, contraseña y aceptación del uso de datos. Todo viaja en los datos del registro y la base crea el perfil y las plantillas al instante (`crear_categorias_iniciales`). Si el correo debe confirmarse, al entrar la primera vez todo ya está listo.

**Perfil** (`perfiles`): nombre, edad, celular, correo (copiado de Auth), usos (siguen a las plantillas activas), origen y fecha de consentimiento. Nunca contraseñas. La persona lo edita en **Mi perfil**, donde también cambia su contraseña. Si a una cuenta le falta celular o edad, la web lo pide al entrar (una vez por día si elige "Ahora no").

**Olvidé mi contraseña:** enlace en el inicio de sesión → correo con enlace → la web pide la nueva contraseña.

**Hoja de registro de usuarios** (`google-sheets/RegistroUsuarios.gs`, en la hoja "Caja Personal – Registro de cuentas"):
1. En la web, como administrador: **Cuentas → Hoja de registro de usuarios → Generar clave** (`generar_clave_registro`, empieza con `regp_`).
2. En la hoja: Extensiones → Apps Script → archivo `RegistroUsuarios` con este código → ejecutar `cpuInstalar`.
3. Caja Personal → Conectar registro de usuarios… → pegar la clave.

Pestaña **USUARIOS** (una fila por persona: nombre, edad, teléfono, correo, uso, registro, correo confirmado, último ingreso, movimientos, último movimiento, ingresos, gastos, saldo, atajo, hoja, cómo se registró, consentimiento, actualizado) y **RESUMEN** (totales y conteo por uso). Se sincroniza cada minuto (`registro_usuarios`). Nombre, Edad y Teléfono (columnas lila) se pueden corregir en la hoja y suben a la plataforma (`registro_guardar`); si un valor no es válido, queda una nota en la fila y no se pisa. La clave de la hoja del IMPORTDATA también sirve.

**Marca:** isotipo (caja + moneda con la barra de S/) según el manual de identidad, en color y negativo (`isotipo-color.svg`, `isotipo-negativo.svg`), ícono de app (`icono-app.svg`, `icon-*.png`), eslogan "Tu plata, en orden.", texto verde pequeño en `#047857` para contraste AA.

**Accesibilidad:** enlace "Saltar al contenido", mensajes y avisos con `aria-live`, foco en el primer campo con error, etiquetas en todos los campos, `autocomplete` para nombre, teléfono y contraseñas.

Migración: `20261123190000_perfiles_y_registro.sql` (también corrige `_copiar_plantilla`, que fallaba con la plantilla Personal).

## Enfoque personal en la web pública y hoja de datos por cuenta (24/11/2026)

**Web pública = enfoque personal.** El registro va directo a los datos (nombre, edad, celular, correo, contraseña) y la cuenta se crea con la plantilla **Personal**. No aparece la elección de uso ni "Mis actividades" para cuentas nuevas. Las cuentas que ya tienen un trabajo (Fabricio: Taxista + Vendedor; Luis: Maestro de obra) siguen viendo sus paneles.

**Piloto con usos:** se ve en la misma web con `?usos=1` (registro con "¿Para qué usarás tu caja?") y queda guardado en la rama `piloto-usos`. El interruptor es `USOS_ABIERTOS` en `index.html`.

**Hoja de datos por cuenta.** Cuando una cuenta creada en la web confirma su correo, el script `RegistroUsuarios.gs` (hoja Registro de cuentas):
1. Crea una vez la plantilla "Caja Personal – Plantilla de hoja de datos" (RESUMEN con el mes, el total, los últimos 12 meses y gastos por categoría; MOVIMIENTOS).
2. La copia como "Caja Personal – Nombre" en la carpeta "Caja Personal · Hojas de usuarios" del Drive del administrador y la comparte con el correo de la persona (solo lectura). Si el correo no tiene cuenta de Google, queda una nota.
3. Guarda el enlace en el perfil (`hoja_registrar`): la persona lo ve en **Mi perfil → Tu hoja de datos**.
4. Cada minuto copia sus movimientos si cambiaron (`hoja_movimientos`, comparando una huella de conteo y última modificación).

La aceptación de datos del registro lo dice: la hoja queda en la cuenta de Caja Personal y el administrador puede verla. Migración: `20261124230000_hoja_de_datos_por_cuenta.sql`.

## Registro en 3 pasos, privacidad y Comando de la caja (09/12/2026)

**Registro (web pública):** 1) Tus datos: nombres, apellidos, fecha de nacimiento (14+), celular y correo. 2) Tu plan: **Personal** activo (resumen, presupuesto, pagos fijos, atajo y hoja de cálculo personal); **Taxista, Maestro de obra y Vendedor** se ven "En preparación" con el botón **Avísame** (`perfiles.interes_usos`). 3) Contraseña y aviso de privacidad; aquí se crea la cuenta. Con `?usos=1` el paso 2 deja elegir los trabajos (piloto). Migración `20261209150000_registro_tres_pasos.sql` (`nombres`, `apellidos`, `fecha_nacimiento`, `interes_usos`; la edad se calcula de la fecha).

**Privacidad:** el administrador solo ve los datos de cada cuenta (nombre, contacto, plan, estado y actividad). Nunca montos, saldos, movimientos, hojas ni contraseñas.
- `admin_cuentas`, `cuentas_hoja` y `registro_usuarios` ya no devuelven montos (columnas vacías).
- `hoja_movimientos` está desactivada: ya no se copian movimientos a hojas del Drive del administrador; `registro_usuarios` ya no pide hojas nuevas.
- La función `admin` ya no fija contraseñas ajenas (envía el correo para que la persona elija la suya) y solo genera la clave de hoja de la propia cuenta del administrador.

**Hoja de cálculo personal (Mi perfil):** la persona genera su clave de lectura (`generar_mi_clave_lectura`, empieza con `leer_`, se muestra una sola vez) y pega en la celda A1 de una hoja nueva de su Drive `=IMPORTDATA(".../functions/v1/mi-hoja?clave=…")`. La función `mi-hoja` (sin JWT, se autentica con la clave) devuelve sus movimientos en CSV. Solo lectura.

**Comando de la caja (`comando/`):** página aparte solo para administradores (misma cuenta de Caja Personal). Cuentas, nuevas, activas, sin confirmar, suspendidas, quién espera cada plan; lista con buscador; por cuenta: activar o quitar planes, enviar enlace de contraseña, suspender o reactivar; crear cuentas (la persona recibe el correo para elegir su contraseña); clave de la hoja Registro de cuentas y de la propia hoja de control general. Lee `comando_cuentas()` a través de la función `admin`. Tiene modo "Ver con datos de ejemplo".

Migración `20261209160000_privacidad_y_comando.sql` (`claves_lectura`, `comando_cuentas`, `generar_mi_clave_lectura`, `mi_hoja`).

Pendiente: las hojas de datos que ya existían en el Drive del administrador (carpeta "Caja Personal · Hojas de usuarios" y la de Luis) dejaron de actualizarse; falta decidir si se borran o se entregan a sus dueños.

## Resumen general, registro por foto, Conductor y reporte PDF (09/12/2026)

**Resumen:** arriba, la **caja personal general** de todos los meses (saldo, entró y salió en total, lo que queda en promedio por mes, este mes contra el anterior y un gráfico de los últimos 12 meses). Abajo, **Por periodo**: el selector de mes con la caja del periodo, la caja por actividad, presupuesto y pagos fijos, gastos y entradas por categoría y los movimientos del periodo.

**Registrar por foto:** botón "Por foto" en Resumen y Movimientos, y pestaña en Nuevo movimiento. La foto de una hoja de registro, cuaderno o recibo se achica en el navegador y la función `leer-foto` la lee con IA (Claude, modelo en `MODELO_FOTO`, por defecto `claude-sonnet-5-5`). Devuelve filas con fecha, tipo, detalle, categoría, monto y confianza; la persona las revisa, corrige y guarda (origen `foto`). Nada se guarda sin revisar y la foto no se almacena. Necesita el secreto `ANTHROPIC_API_KEY` en Supabase → Edge Functions → Secrets. En el ejemplo y en la vista previa muestra una lectura inventada.

**Conductor:** el panel Taxi se llama Conductor. **Atajo iPhone** salió del menú por ahora (quedará para videos tutoriales).

**Compartir → Reporte en PDF:** del mes o de todo el historial, con caja, entradas, salidas, gastos y entradas por categoría, resultado por actividad y, opcional, cada movimiento. Se arma en el navegador (jsPDF); en el teléfono se puede enviar directo por WhatsApp o correo.

## Aprende y hoja Registro de cuentas v3 (09/12/2026)

**Aprende:** nueva sección del menú (reemplaza a Atajo iPhone) con 8 tutoriales básicos y 2 por plan (Conductor y Obras, solo si la cuenta los tiene). Cada tarjeta muestra los pasos, la duración, un botón para probarlo al momento y el avance ("3 de 8 vistos", guardado en el navegador). Los videos se agregan pegando su enlace en `video` dentro de `TUTORIALES` en `index.html`. El atajo de iPhone queda como tutorial avanzado que abre su guía.

**Hoja Registro de cuentas v3** (`google-sheets/RegistroUsuarios.gs`): sin montos ni hojas por persona. Columnas: nombres, apellidos (editables), nacimiento, edad, celular (editable), correo, plan, pidió aviso de, estado (activa, sin confirmar, suspendida), registro, último ingreso, movimientos, último movimiento, atajo, hoja personal, cómo se registró, aceptó privacidad. RESUMEN agrega cuentas suspendidas, hojas personales y quién espera cada plan. Migración `20261209180000_registro_hoja_v3.sql` (`registro_usuarios` con los datos nuevos y `registro_guardar` que acepta nombres y apellidos; el formato anterior sigue funcionando).

## Pagos fijos y presupuesto editables desde la web (09/12/2026)

- **Pagos fijos:** botón **Editar** (o **Agregar** si no hay) con sugeridos (luz, agua, internet, celular, gas, alquiler, streaming, gimnasio, estudios, seguro, cuota de préstamo), nombre, categoría, monto previsto y día. Cada pago pendiente tiene **Pagar**, que abre Nuevo movimiento lleno y lo vincula con su `ID recurrente`. Arriba de la lista: previsto, pagado y lo que falta del mes elegido en Por periodo.
- **Nuevo movimiento:** en un gasto aparece "¿Es un pago fijo?" con los servicios (✓ si ya se pagó ese mes); elegir uno llena categoría, monto y descripción y lo marca como pagado. Se ven 12 categorías antes de "Ver todas".
- **Presupuesto:** botón **Editar** (o **Crear**) con el límite de cada grupo para el mes, qué categorías entran en cada grupo y la opción de usar los límites en los meses siguientes. Otros años se guardan en `presupuesto.otros`.
- Ahora se ven en todas las cuentas propias, no solo en las de control general. Se guardan con `guardar_mi_config` (migración `20261209190000_config_desde_la_web.sql`). Si la hoja de control general cambia PRESUPUESTO o PAGOS FIJOS, la hoja vuelve a mandar su versión.

**Pagos fijos reconocidos por nombre (09/12/2026):** un gasto del mes cuenta como pago de un fijo si tiene su `ID recurrente` o, si no, si su subcategoría (o su descripción, en la misma categoría) nombra el servicio (por ejemplo "Internet"). El panel ordena primero lo vencido, luego lo que vence y deja los pagados en un bloque plegable, con "X de N pagados" y lo que falta pagar.

**Resumen mes a mes y pagos fijos en Movimientos (09/12/2026):** el selector "Por periodo" se reemplazó por flechas ‹ › en cada cuadro (caja del mes, caja por actividad, presupuesto, pagos fijos, gastos, entradas y movimientos del mes); cada uno cambia de mes por su cuenta y "Volver todos a este mes" los junta. En Movimientos cada gasto que cuenta como pago fijo lleva la etiqueta "Pago fijo · Servicio" ("¿…?" si solo se reconoció por nombre), hay filtro "Solo pagos fijos" y, al editar, se puede vincular a otro pago fijo, desvincular o marcar "No es pago fijo" (`ID recurrente` = "ninguno").

**Calculadora de obras más clara (10/12/2026):** cada partida muestra "Tu costo / und." con su desglose (cuadrilla + gastos + materiales), "Cobras / und." con la tarifa sugerida visible y un botón **Usar**, y "¿Cómo se calculó la tarifa sugerida?" con el paso a paso (jornal + comida + pasaje ÷ rendimiento, gastos operativos, gastos generales y utilidad). "Tu costo y tu utilidad" explica cada línea. **Generar imagen del presupuesto** dibuja en el navegador un PNG listo para WhatsApp (empresa de Mis precios, partidas, total, adelanto, condiciones y materiales); el PDF queda como opción secundaria.

## Presupuesto en PDF formal (dic 2026)
- El botón PDF de la calculadora y de cada obra arma un PDF real (jsPDF) en hoja A4, letra Times, solo en blanco y negro y sin la marca de la app.
- Trae: encabezado con los datos de Mis precios, número de presupuesto y fecha; tabla de partidas; total; el monto en letras ("Son: …"); condiciones con adelanto y saldo; validez de la oferta; firmas; y "Página x de y".
- Anexos opcionales: materiales y análisis de costos (uso interno).
- Si el generador no carga (sin internet), se usa la impresión del navegador con el mismo estilo formal.

## Mi cuenta y la imagen formal (dic 2026)
- "Compartir" ahora se llama **Mi cuenta**. Arriba hay una tarjeta con nombre, correo, Mi perfil y Cerrar sesión; debajo, el reporte en PDF y compartir la cuenta. Se ve siempre, también si estás mirando una cuenta compartida (en ese caso sin la parte de dar acceso).
- En el teléfono, la barra de abajo muestra solo Resumen, Movimientos, Conductor, Obras y Mi cuenta. Aprende y Comando (solo para el administrador) pasan a la tarjeta de Mi cuenta.
- La imagen del presupuesto tiene el mismo diseño formal del PDF: hoja A4 en blanco y negro, letra Times, y materiales opcionales al final.

## Revisa tu documento (editor del presupuesto)
- En Obras → presupuesto: "Preparar presupuesto" y "Lista de materiales" abren el editor antes de descargar.
- Pestaña Presupuesto: cliente, obra, ubicación, tipo de servicio, descripción, trabajos (nombre, detalle, und., cantidad, precio; agregar y quitar), IGV, adelanto, condiciones y nota.
- Pestaña Lista de materiales: nota y materiales editables (agregar y quitar).
- Los cambios son solo para el documento y se recuerdan mientras no cambien las partidas de la calculadora. "Restablecer" vuelve a cargar todo.
- "Ver como imagen" arma la hoja (o las hojas) en PNG; "Descargar PDF" arma las mismas hojas en A4, con la lista de materiales y el análisis de costos si se marcan.
- Diseño: blanco y negro, Times, tablas sin recuadros (solo líneas), descripción en recuadro, nota corta.
- Editor en modo sencillo: a la vista solo cliente, trabajos (nombre, cantidad, precio) y total. "Ver unidad y detalle" muestra más campos; "Más opciones" guarda obra, descripción, condiciones, nota, PDF y restablecer.
- Calculadora de obras con vista **Sencilla** (por defecto) y **Completa**. La sencilla muestra quién compra los materiales, adelanto, trabajos (cantidad y precio) y tres números: le cobras, te cuesta, ganas. La completa muestra gastos generales, utilidad, plazo, IGV, costo por unidad y el paso a paso.

## Caja FA (piloto, 14/12/2026)

Una caja aparte para cuando **el administrador guarda el dinero de una persona** y hace los movimientos por ella: el efectivo o los Yapes que recibe, los pagos a terceros, el efectivo y las transferencias que le devuelve, y las compras.

- **Solo el administrador la activa**, desde el Comando (cuenta de la persona → **Caja FA → Activar**). Ninguna cuenta nueva la trae. Quitarla no borra nada.
- **La persona solo la ve:** en su menú aparece **Caja FA** con lo guardado ahora, lo que entró y salió, y cada movimiento con el saldo que quedó ("Quedó"). Filtros por entradas/salidas, mes y búsqueda. En el Resumen hay un aviso que lleva a la Caja FA. No puede registrar, cambiar ni borrar nada ahí (lo impide la base de datos, no solo la pantalla).
- **El administrador la maneja** en el Comando (**Cajas FA** en la columna derecha, o **Abrir su Caja FA** en la cuenta): registra, corrige y elimina movimientos (Entró / Salió, fecha, monto, medio, categoría, persona y descripción). Del resto de la cuenta sigue sin ver nada: la caja personal es privada.
- **Cajas FA en la propia plataforma del administrador:** en su menú aparece **Cajas FA** (solo para administradores). Arriba, una tarjeta por cada cuenta con Caja FA y su saldo; al elegir una se ve el mismo panel que ve la persona (guardado, entró, salió, movimientos con "Quedó") más **+ Registrar movimiento** y **Editar** en cada fila (desde Editar también se elimina, con dos toques). Siempre carga lo último al entrar. Las cuentas se leen con la función `admin` (acción `listar`) y los movimientos con `caja_fa_movimientos`.
- **Quién maneja cada Caja FA (responsable):** en el Comando, dentro de la Caja FA de la cuenta, se escribe el correo de la cuenta que guarda el dinero (`caja_fa_responsable`). Esa cuenta, sin ser administradora, ve en su menú **Cajas FA** y en su Resumen el cuadro **Cajas FA que manejas** (cada caja con su saldo), y puede registrar, corregir y eliminar sus movimientos. No ve nada más de la otra persona. La Caja FA de Luis la maneja **fabriciotj15@hotmail.com**. Funciones: `mis_cajas_fa` (las cajas que maneja quien llama; el administrador ve todas) y `_maneja_fa`. Migración `20261214220000_caja_fa_responsable.sql`.
- La bienvenida "tu caja está lista" tiene **Omitir por ahora** y no aparece a cuentas que ya tienen movimientos en su Caja FA.
- Los movimientos de la Caja FA no cuentan en la caja personal (Resumen, Movimientos, presupuesto, reportes).
- **Luis Tueros** ya la tiene: sus 48 movimientos (10/10 al 07/12/2026) pasaron a su Caja FA sin cambiar ningún dato.

Base de datos: columna `movimientos.caja` (`personal` o `fa`), tabla `cajas_fa`, funciones `caja_fa_activar`, `caja_fa_movimientos`, `caja_fa_guardar`, `caja_fa_eliminar` (solo administrador), `comando_cuentas` con `caja_fa` y `estado_cuenta` con `caja_fa`. Migraciones `20261214210000_caja_fa.sql` y `20261214211000_caja_fa_luis.sql`.

## Ventas · Ropa

Sección **Ventas** (aparece en cuentas con la actividad Vendedor): negocio con su rubro (por ahora ropa), con cuatro pestañas.
- **Inicio:** vendido, prendas, ventas y lo que te queda del mes; reparto por canal (Directa, Feria, En línea) y avisos (feria abierta, stock negativo, ventas bajo costo, prendas sin talla o color o sin costo).
- **Catálogo:** prendas únicas y lotes por cantidad, con buscador y filtros. Cada ficha muestra precio, costo, ganancia, stock, historial de stock con su motivo y en qué canal se vendió. Ajustes de stock: compra, devolución, regalo, pérdida, corrección.
- **Ferias:** registro del día: lo que llevas, ventas rápidas, gastos (alquiler, parqueo, comida) y cierre. Al cerrar, lo vendido entra a la caja como Venta de canal Feria (una línea por prenda con código, otra con los lotes y los gastos como costo de venta).
- **Registro de ventas:** las ventas de la sección y las de la caja que no salieron de ella, con comprobante por WhatsApp y anulación.

Cada venta directa o en línea crea un movimiento **Venta** por prenda, con `Código producto`, `Unidades` y `Canal de venta` en `extra`, así baja también el stock en la hoja de inventario conectada.

Stock = `stock_inicial` (al corte) + ajustes − prendas vendidas en la sección − ventas que lleguen de la hoja con su código después del corte.

Tablas: `ventas_negocios`, `ventas_productos`, `ventas_ajustes`, `ventas_ferias`, `ventas` (migración `20261215200000_ventas_ropa.sql`).
