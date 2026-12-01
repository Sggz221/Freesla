# Freesla
Native dynamic notch app for macbook

## Qué hace

- **Isla sobre el notch**: se expande con un spring **al hacer clic** (el hover no la abre) y se contrae al sacar el
  ratón. Negra (#000000, como el notch físico); expandida, una franja fina en el borde inferior se funde en el cristal
  del sistema (`glassEffect`, tintado para no dificultar la lectura; se puede apagar en ajustes) y un reflejo fino
  marca el contorno. El **candado** de la esquina superior derecha la deja abierta aunque saques el ratón.
- **Categorías**: la isla expandida se organiza en *Música*, *Archivos*, *Herramientas*, *Sistema* y *Agentes*, con
  una barra de iconos a la izquierda para cambiar entre ellas. Recuerda la última elegida, y salta sola a la que toca
  al arrastrar un archivo (Archivos) o al terminar el temporizador (Herramientas).
- **Tamaño del notch**: sin nada que mostrar, la isla contraída mide exactamente lo mismo que el notch (no asoma por
  los lados ni tapa el menú de las apps). Solo se ensancha con "orejas" cuando suena música o el agente está
  trabajando/terminando.
- **Monitores sin notch**: la hora del sistema (formato 12/24 h de macOS) va centrada en la isla.
- **Música** (TIDAL o cualquier reproductor): carátula en miniatura y barras animadas en el notch (quietas si está en
  pausa; la oreja solo desaparece cuando no hay reproductor). En la categoría *Música*: carátula grande, barra de
  progreso en la que puedes hacer clic o arrastrar para saltar, ±10 s, pausa, siguiente y reiniciar (doble clic:
  canción anterior).
- **Agentes de código (Claude Code y Codex CLI)**: logo del agente con anillo del % de su ventana de 5 h; aviso al
  terminar cada tarea y cuando necesita tu atención (punto naranja, que desaparece al contestar). Con varias sesiones a
  la vez (de uno o de los dos agentes), manda la más urgente y se indica cuántas más hay en marcha. La categoría
  *Agentes* tiene una pestaña *Sesiones* con todas las recientes y su estado, y una por agente con su uso de 5 h y
  semanal (en Claude Code, además, tokens por día, de la sesión y tok/s). Se conectan con un clic en Ajustes →
  *Agentes de código* (ver [Requisitos](#requisitos-y-configuración)).
- **Sistema**: gráficas en tiempo real (líneas con degradado, último minuto) de CPU, GPU, memoria y red, más chip,
  núcleos, RAM, versión de macOS y tiempo encendido. Mide cada segundo con la isla abierta y cada 5 s cerrada (para
  que al abrir ya haya historial); se puede apagar en ajustes y entonces no mide nada.
- **Estante**: suelta archivos en la isla (se expande sola al arrastrar) y sácalos arrastrando.
- **Permisos de los agentes desde la isla**: cuando Claude Code o Codex piden permiso, la isla se abre con el agente,
  el comando, archivo o URL que quiere usar y los botones *Permitir*, *Permitir siempre* (solo Claude Code, y solo si
  sugiere una regla concreta; nunca amplía permisos de forma genérica), *Denegar* y *En el terminal*. Se activa por
  agente en Ajustes → *Agentes de código* → *Contestar sus permisos desde la isla*, que añade un hook
  `PermissionRequest` a su configuración (con copia del archivo original); reinicia las sesiones abiertas. Si Freesla
  no está abierto, no contestas a tiempo (30 s por defecto) o eliges *En el terminal*, el agente pregunta en el
  terminal como siempre.
  Las preguntas al usuario y la aprobación de planes (`AskUserQuestion`, `ExitPlanMode`) nunca se contestan desde aquí.
  Limitaciones de Claude Code: en **auto mode** el clasificador decide solo y el hook no se ejecuta (solo verás peticiones
  en modo normal/manual, o cuando auto mode no apruebe algo); en sesiones no interactivas (`claude -p`) no hay terminal
  donde contestar, así que *En el terminal* equivale a no aprobar. Si contestas en el terminal mientras la isla espera,
  la petición desaparece sola en cuanto el agente sigue adelante (necesita la integración de estado).
- **AirDrop**: junto al estante hay una zona de AirDrop. Suelta archivos en ella (o arrástralos desde el estante) y
  se abre el selector de AirDrop del sistema para que elijas el dispositivo; un clic envía todo el estante, y cada
  archivo del estante tiene "Enviar por AirDrop" en su menú contextual. macOS no permite elegir el destinatario por
  código, por eso el selector es el del sistema.
- **Portapapeles**: historial de los últimos 10 textos copiados, en una pestaña de la categoría *Archivos* (junto al
  estante). Clic en uno para volver a copiarlo. Solo vive en memoria y se ignoran las copias que
  marcan los gestores de contraseñas.
- **Batería**: solo con la isla expandida. Al bajar del umbral (20 % por defecto, y de nuevo a la mitad) sin cargador, la isla se abre
  sola 10 s con el aviso en rojo.
- **Batería de dispositivos Bluetooth**: junto a la del Mac, hasta dos dispositivos (los de menos carga) con icono
  y porcentaje; el tooltip da el nombre y, en AirPods, izquierdo/derecho/estuche. Lee tres fuentes: el servicio
  estándar de batería BLE (CoreBluetooth: macOS pedirá permiso de Bluetooth la primera vez), el registro de IOKit
  (teclados, ratones, mandos), `system_profiler` (AirPods) y, para **auriculares Nothing / CMF**, su protocolo
  propio por RFCOMM (el de la app Nothing X; abre el canal, pide la batería y lo cierra, así que no bloquea a
  Nothing X). Un dispositivo que no publique su batería por ninguna de ellas no aparece. También avisa (isla abierta 10 s) al bajar del 20 % y del 10 %.
- **Temporizador / pomodoro**: en la categoría *Herramientas*. Presets de enfoque y
  descanso, minutos personalizados, pausa, +1 min y cancelar. Con la isla contraída, la cuenta atrás aparece en la
  oreja izquierda (junto a las barras de música si suena algo). Al terminar, la isla se abre sola con un sonido.
- **Ajustes** (menú de la barra → *Ajustes…*, ⌘,): qué módulos se muestran, umbral de batería baja y cuánto tiempo
  se queda abierta la isla en los avisos, tamaño del historial del portapapeles, duraciones del temporizador, abrir al
  iniciar sesión y cambiar el atajo global.
- **Atajo global** (por defecto ⌃⌥N, configurable): expande o contrae la isla desde el teclado (se queda abierta hasta que repitas el atajo o
  pases el ratón por encima y lo saques). También está en el menú de la barra.
- **Icono en la barra de menús**: el logo de Freesla (imagen *template*, se tiñe sola en modo claro/oscuro). El menú
  permite actualizar el uso de Claude, vaciar el estante, abrir Freesla al iniciar sesión y salir.
  Para que el inicio automático sea fiable, instala la app en `/Applications` y actívalo desde ahí.

> **Estado: pre-lanzamiento (0.x).** La app aún no está terminada; pueden cambiar cosas y haber errores.

## Instalación

### Opción 1: descargar el release

1. Descarga `Freesla-0.5.0.dmg` desde [Releases](https://github.com/Sggz221/Freesla/releases) y ábrelo.
2. Arrastra `Freesla` a la carpeta `Applications` de la ventana (necesario para que el inicio automático sea fiable).
3. La app está firmada con un certificado de desarrollo, **no notarizada**, así que macOS la bloqueará la primera
   vez. Quita la cuarentena y ábrela:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Freesla.app
   open /Applications/Freesla.app
   ```

   (Alternativa: intenta abrirla, y luego *Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente*.)
4. Haz clic en el icono de Freesla de la barra de menús y activa **Abrir al iniciar sesión** si quieres.
5. Opcional, para el estado de tus agentes de código: Ajustes → *Agentes de código* (ver [Requisitos](#requisitos-y-configuración)).

### Opción 2: compilar desde el código

```sh
git clone https://github.com/Sggz221/Freesla.git
cd Freesla
open Freesla.xcodeproj
```

En Xcode, elige tu equipo en *Signing & Capabilities* (vale un Apple ID gratuito) y pulsa ⌘R. Para una app suelta:
`xcodebuild -scheme Freesla -configuration Release -derivedDataPath build build` deja `Freesla.app` en
`build/Build/Products/Release/`.

Para generar el instalador `.dmg` (requiere `brew install create-dmg`; la primera vez macOS pide permiso de
Automatización para que la terminal controle Finder): `./scripts/make-dmg.sh` deja `build/Freesla-<versión>.dmg`.

### Desinstalar

Desactiva *Abrir al iniciar sesión*, sal de la app, borra `/Applications/Freesla.app` y, si quieres,
`~/Library/Application Support/Freesla` y los hooks de `~/.claude/settings.json`.

## Requisitos y configuración

- macOS 26+. App Sandbox desactivado (necesita leer `~/.claude`, el Llavero y lanzar `/usr/bin/perl`).
- **Firma**: el `DEVELOPMENT_TEAM` del proyecto es el del autor; elige el tuyo en Signing & Capabilities
  (vale un Apple ID gratuito).
- **Música**: usa [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3), ya compilado en
  `Freesla/Resources/MediaRemoteAdapter/`. Para recompilarlo: `./scripts/build-mediaremote-adapter.sh`.
  Las posiciones de `seek` van en microsegundos y TIDAL ignora `seek 0` (por eso "reiniciar" pide 1 µs).
- **Uso de Claude**: lee el token de Claude Code del Llavero (`Claude Code-credentials`) y consulta el mismo
  endpoint que `/usage`. Hay que haber iniciado sesión en Claude Code.
- **Uso de Codex**: no tiene API documentada. Se lee del último evento `token_count` con `rate_limits` de sus archivos
  de sesión (`~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl`), así que solo se actualiza cuando usas Codex.
- **Agentes de código**: en Ajustes → *Agentes de código*, cada agente tiene dos interruptores:
  - *Mostrar su estado en la isla*: añade hooks (`UserPromptSubmit`, `Stop`, `PostToolUse` y, según el agente,
    `Notification` o `PermissionRequest` y `SessionEnd`) que ejecutan
    `~/Library/Application Support/Freesla/hooks/agent-event.sh <agente>`. El script deja cada evento en
    `agent-events/` con el agente delante del nombre del archivo.
  - *Contestar sus permisos desde la isla*: añade el hook `PermissionRequest` con `permission-hook.sh <agente>`.

  Claude Code los lee de `~/.claude/settings.json` y Codex de `~/.codex/hooks.json` (mismo formato). La primera vez se
  guarda una copia del archivo (`<archivo>.freesla-backup`) y solo se toca la clave `hooks`. Reinicia las sesiones
  abiertas tras cambiarlos. **Codex** no ejecuta hooks nuevos hasta que los aceptas: abre Codex, escribe `/hooks` y
  acepta los de Freesla (solo una vez; los comandos no cambian entre versiones de Freesla). Los hooks de estado que
  se añadían a mano en versiones anteriores siguen funcionando, y el interruptor los sustituye por los nuevos.

## Estructura

```
Freesla/
  App/        punto de entrada y AppDelegate (crea servicios y panel, detecta el ratón)
  Island/     vistas SwiftUI de la isla (Categories/: una vista por categoría de la isla expandida)
  Panel/      NotchPanel (ventana flotante sobre el notch) y utilidades de pantalla
  Services/   música, uso de Claude, eventos del agente, estante, monitor del sistema…
scripts/      icono de la app, fondo e instalador .dmg
Design/       logos originales (blanco y negro)
```

## Créditos

- El protocolo RFCOMM de Nothing / CMF se ha reimplementado a partir de la documentación de ingeniería inversa de
  [BudsLink](https://github.com/maniacx/BudsLink), [ear-web](https://github.com/radiance-project/ear-web) y
  [earctl](https://github.com/DaanHessen/earctl).
