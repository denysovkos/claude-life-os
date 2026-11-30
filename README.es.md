<p align="center">
  <img src="brand/logo.png" width="120" alt="Life OS">
</p>

<h1 align="center">Life OS</h1>

<p align="center">
  <b>Tu papeleo, resuelto.</b><br>
  Un skill de Claude de código abierto para Gmail, Google Drive y Supabase
</p>

<p align="center">
  <a href="https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.zip"><img src="https://img.shields.io/badge/Descargar-life--os.zip-D97757?style=for-the-badge&logo=anthropic&logoColor=white" alt="Descargar life-os.zip"></a>
</p>

<p align="center">
  <a href="https://github.com/denysovkos/claude-life-os/releases/latest"><img src="https://img.shields.io/github/v/release/denysovkos/claude-life-os?style=flat-square&color=D97757&label=release" alt="Latest release"></a>
  <a href="https://github.com/denysovkos/claude-life-os/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/denysovkos/claude-life-os/ci.yml?branch=main&style=flat-square&label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denysovkos/claude-life-os?style=flat-square&color=1F2937" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/languages-10-4C8BD9?style=flat-square" alt="10 languages">
  <img src="https://img.shields.io/badge/countries-15-3FA37A?style=flat-square" alt="15 countries">
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.uk.md">Українська</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pl.md">Polski</a> · <a href="README.fr.md">Français</a> · <b>Español</b> · <a href="README.it.md">Italiano</a> · <a href="README.nl.md">Nederlands</a> · <a href="README.ru.md">Русский</a> · <a href="README.pt.md">Português</a></p>

<p align="center">
  <img src="brand/linkedin-card.png" width="100%" alt="Life OS: resumen diario y respuestas en cualquier chat de Claude">
</p>

Un sistema personal para el papeleo. Lee tu Gmail y tu Google Drive, mantiene un índice
de cada documento formal, carta, contrato y factura en una base de datos que es tuya, y se
asegura de que no se te pase ningún plazo, renovación ni vencimiento. Le preguntas en
lenguaje normal, en cualquier chat de Claude: «cuándo caduca mi pasaporte», «¿todavía
puedo darme de baja del gimnasio?», «qué dice el contrato de alquiler sobre mascotas».

Lo construyó una persona para su propia vida, usándolo a diario durante un mes, y ahora
se está convirtiendo en algo que cualquiera puede instalar. No hace falta programar:
Claude te guía en cada paso.

## Instalación

Esto es para Claude normal: claude.ai en el navegador, o la app de Claude en el
ordenador o el móvil.

**1. Descarga el skill: [life-os.zip](https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.zip)** (no lo descomprimas). Es un solo skill
que lo contiene todo: instalación, correo, archivos, comprobación nocturna, revisión
mensual y respuestas a tus preguntas. El enlace siempre apunta a la versión más reciente
([todas las versiones](https://github.com/denysovkos/claude-life-os/releases)).

**2. Añádelo a Claude.** En Claude abre **Settings** → **Capabilities**, activa
**Code execution and file creation** (los skills lo necesitan) y luego, en **Skills**,
pulsa **Upload skill** y elige `life-os.zip`.

**3. Conecta tus cuentas.** **Settings** → **Connectors**: Google Drive, Gmail y
Supabase; si quieres también Google Calendar, Todoist, Craft.

**4. Abre un chat nuevo y escribe: `set up life os`.** A partir de aquí guía Claude. Hace
unas preguntas (tu idioma, tu país, qué apps usas), crea la base de datos y las carpetas
de Drive, y comprueba cada paso antes del siguiente.

**5. Instala el puente de Google Apps Script** cuando Claude lo pida. Es un archivo que
se ejecuta en tu cuenta de Google cada 15 minutos, aunque Claude no esté funcionando
(nombres de botones en inglés; Google puede mostrarlos en español):

- script.google.com → **New project** → pega el código que te muestra Claude → guarda;
- **Project Settings** → **Script Properties** → añade `SUPABASE_URL` y
  `SUPABASE_SECRET_KEY` (Claude te dice dónde encontrarlos; la clave va solo ahí, nunca en
  un chat);
- elige la función `install` → **Run** → **Review permissions** → tu cuenta → «Google
  hasn't verified this app» → **Advanced** → **Go to Life OS bridge (unsafe)** →
  **Select all** → **Allow**. El aviso es normal: es tu propio script y solo se ejecuta
  en tu cuenta.

Paso a paso, con la explicación de cada permiso (en inglés):
[docs/apps-script.md](docs/apps-script.md).

**6. Deja que funcione cada noche.** Claude no arranca solo, así que crea cuatro
ejecuciones programadas, mejor de noche y en este orden: correo a las **01:05**, archivos
a las **02:05**, la comprobación nocturna con tu resumen diario a las **03:05** y la
revisión mensual el día 1 a las **04:05**. El correo primero, porque su clasificación le
dice al puente qué adjuntos copiar; los archivos una hora después los indexan esa misma
noche; la comprobación al final, para que el resumen de la mañana lo incluya todo. Créalas como tareas programadas en Claude, cada una con el prompt de
[docs/scheduling.md](docs/scheduling.md) (en inglés).

Eso es todo, unos 30 minutos. Más adelante, en cualquier momento, escribe
**`life os doctor`**: revisa todo el sistema y te dice exactamente qué arreglar.

**Actualizar:** descarga [life-os.skill](https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.skill) (el mismo skill, empaquetado para
actualizar), abre el skill instalado en **Settings → Capabilities → Skills** y sustitúyelo
por ese archivo; las versiones anteriores quedan en su historial. Después escribe
`life os doctor`: aplica él
mismo las actualizaciones de la base de datos y las reglas nuevas.


### Qué necesitas

- Una cuenta de Google (Gmail y Google Drive).
- Un plan de Claude con skills y conectores.
- Una cuenta gratuita de [Supabase](https://supabase.com). Supabase es la base de datos
  donde vive el índice; el plan gratuito basta. Claude crea el proyecto por ti.
- Opcional: Todoist para tareas, Craft para el informe mensual. Sin ellos, las tareas y
  los informes llegan por correo y como Google Docs.

## Qué hace por ti

- **Cada noche** lee el correo nuevo, lo clasifica en 10 categorías (facturas,
  administraciones, banco, contratos, viajes, etc.), extrae importes y fechas de pago, y
  crea una tarea cuando tienes que actuar. Viajes y citas se convierten en eventos del
  calendario.
- **Los adjuntos importantes** (facturas, contratos, cartas de la administración) se
  copian automáticamente a Google Drive, se archivan en la carpeta correcta y se indexan
  con su texto completo.
- **Sigue plazos, no solo fechas.** Un permiso de residencia que caduca; una resolución
  que se puede recurrir durante un mes; un seguro que se renueva solo si no lo cancelas
  tres meses antes: cada uno se convierte en un plazo con recordatorios cada vez más
  frecuentes. Cómo se calcula un plazo depende de tu país.
- **Un breve resumen diario**, solo los días en que algo importa. Nunca un «todo bien».
- **Una revisión mensual**: cuánto pagas cada mes, qué ha cambiado, qué puedes cancelar y
  hasta cuándo, qué va en tu declaración de la renta y qué parece raro.
- **Una carpeta de emergencia**: un Google Doc reescrito cada día con tus asuntos
  abiertos, plazos, contratos, seguros, dónde están los originales y a quién llamar.
- **Para todo el hogar.** Dile de quién más lleva los papeles (tu pareja, tus hijos, un
  progenitor) y cada pasaporte, contrato y plazo queda a nombre de esa persona: el
  resumen dice de quién es el pasaporte que caduca, la carpeta de emergencia indica
  quién vive contigo y «¿qué le caduca pronto a Max?» tiene respuesta.
- **Cartas de baja y de recurso.** Di «da de baja el gimnasio» o «recurre la liquidación
  de impuestos» y escribe la carta con lo que ya sabe: el destinatario y su dirección,
  el número de contrato o de expediente, la fecha de baja, cuándo debe llegar y, para
  Alemania, la base legal. La lees y dices que sí; el PDF aparece en Drive junto al
  contrato y en tu correo, con cómo enviarlo. La envías tú, nunca el sistema, y avisa si
  falta la confirmación.

## Tareas en tu gestor de tareas

La base de datos lleva la lista; el gestor de tareas solo la refleja, así que no se
pierde nada si cambias de app o no usas ninguna. Con Todoist recibes:

| Tarea | Cuándo |
|---|---|
| `📅 Daily brief <fecha>: <lo más importante>` | solo los días en que algo importa; el resumen está en la descripción |
| `💌 <categoría> <remitente>: <qué hacer>` | una carta requiere una acción |
| `⚠️ <documento> expires <fecha>: <archivo>` | un documento caduca en 30 días |
| `🧾 Review <mes>: <decisión principal>` | una vez al mes, las decisiones que solo tú puedes tomar |
| `⚠️ <tarea> failed <fecha>` | una ejecución nocturna tuvo errores |

Los títulos están en el idioma que elijas; las palabras `Daily brief` se quedan en inglés
porque así el sistema reconoce su propio resumen. Completar una tarea cierra el plazo que
hay detrás. Más en [docs/tasks.md](docs/tasks.md) (en inglés).

## Ajustes

Todos los ajustes están en una tabla de tu propia base de datos, `life_settings`, y cada
cambio queda registrado en `settings_history`, visible y reversible. Para cambiar algo,
dilo: «cambia el idioma a inglés», «me he mudado a Alemania», «añade a mi hermana a la
carpeta de emergencia». Cuando cambian tu país o sus reglas, los plazos ya calculados se
recalculan, después de que Claude te muestre qué se mueve. Detalles en
[docs/settings.md](docs/settings.md) (en inglés).

## Idiomas y países

El sistema lee correo en cualquier idioma. Sus propios textos (resúmenes, tareas,
informes, carpeta de emergencia, nombres de carpetas) están en estos idiomas:

| Idioma | Estado |
|---|---|
| English, Deutsch, Українська | completos y probados |
| Polski, Français, Español, Italiano, Nederlands, Русский, Português | completa, comprobada con ejemplos sintéticos; se agradece la revisión de hablantes nativos |

Las normas legales (cómo se cuenta un plazo de recurso, cuándo se puede cancelar un
contrato, hasta cuándo devolver una compra, cuándo presentar la declaración) vienen en un
**paquete regional**:

| País | Estado |
|---|---|
| 🇩🇪 Alemania | completo y probado |
| 🇦🇹 🇫🇷 🇪🇸 🇮🇹 🇳🇱 🇵🇹 🇵🇱 🇬🇧 🇺🇸 🇺🇦 🇨🇭 🇧🇪 🇮🇪 🇷🇺 Austria, Francia, España, Italia, Países Bajos, Portugal, Polonia, Reino Unido, Estados Unidos, Ucrania, Suiza, Bélgica, Irlanda, Rusia | beta: escrito a partir de las leyes citadas en cada regla, aún sin revisar sobre el terreno |

En el resto de países el sistema sigue cada fecha que lee, pero usa valores prudentes y
te pregunta por las normas locales. Las correcciones a los paquetes beta o un país nuevo
son muy bienvenidas: [packs/README.md](packs/README.md).

## No es asesoramiento legal

Life OS es una herramienta para llevar el control de tus papeles. No es asesoramiento
legal, fiscal ni financiero. Los plazos, preavisos, plazos de desistimiento y demás
reglas que contiene, incluidos todos los paquetes regionales, son valores generales por
defecto escritos a partir de la ley pública. Pueden estar incompletos, desactualizados o
no ajustarse a tu caso, y no sustituyen a un abogado, a un asesor fiscal ni a la
administración que te ha escrito. El documento que tienes en la mano siempre prevalece
sobre un valor por defecto.

El software se ofrece «tal cual», sin garantía de ningún tipo (ver [LICENSE](LICENSE)).
El autor y los colaboradores no asumen ninguna responsabilidad por un plazo perdido, una
pérdida, un coste u otra consecuencia de usarlo o de confiar en sus respuestas.
Comprueba tú mismo cada plazo y cada decisión que te importe. Texto completo:
[DISCLAIMER.md](DISCLAIMER.md) (en inglés).

## Privacidad y seguridad

Tus datos se quedan en tus propias cuentas: tu Gmail, tu Drive, tu proyecto de Supabase.
No hay ningún servidor intermedio y nadie más tiene acceso. La base está cerrada de modo
que su interfaz pública no devuelve nada; solo Claude (a través de tu propio conector) y
tu propio Apps Script pueden leerla. Los archivos nunca pasan por la IA: Google los mueve
directamente de Gmail a Drive. Detalles en [docs/security.md](docs/security.md) (en
inglés).

## Cómo funciona

Todo lo que tiene que pasar a tiempo lo hacen cosas que no olvidan: Google Apps Script
cada 15 minutos y tareas programadas dentro de la base de datos cada noche. Claude solo
hace lo que requiere criterio: leer una carta y entender qué significa. La base de datos
es la única fuente de verdad; Todoist, Craft y el calendario solo la reflejan.

- [docs/architecture.md](docs/architecture.md): componentes, modelo de datos, el recorrido de una carta.
- [docs/apps-script.md](docs/apps-script.md): instalar el puente.
- [docs/scheduling.md](docs/scheduling.md): el horario nocturno: horas, orden.
- [docs/tasks.md](docs/tasks.md): qué llega al gestor de tareas y cómo se cierra.
- [docs/settings.md](docs/settings.md): todos los ajustes y qué pasa cuando cambia uno.
- [docs/security.md](docs/security.md): claves, permisos, qué ve la IA, copias de seguridad.
- [docs/troubleshooting.md](docs/troubleshooting.md): cada fallo del original y cómo se arregla.

## Estado

Temprano. La base de datos, el puente y el procesamiento de correo funcionaron a diario
durante un mes en la versión privada original y después se generalizaron. El skill de
instalación y los paquetes son nuevos. Habrá asperezas; por favor, infórmalas.
