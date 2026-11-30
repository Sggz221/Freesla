# Freesla
Native dynamic notch app for macbook

## Qué hace

- **Isla sobre el notch**: se expande con un spring **al hacer clic** (el hover no la abre) y se contrae al sacar el
  ratón. Negra (#000000, como el notch físico), y en el 25 % inferior se funde en el cristal del sistema (`glassEffect`).
- **Tamaño del notch**: sin nada que mostrar, la isla contraída mide exactamente lo mismo que el notch (no asoma por
  los lados ni tapa el menú de las apps). Solo se ensancha con "orejas" cuando suena música o el agente está
  trabajando/terminando.
- **Monitores sin notch**: la hora del sistema (formato 12/24 h de macOS) va centrada en la isla.
- **Música** (TIDAL o cualquier reproductor): barras animadas en el notch (quietas si está en pausa; la oreja solo desaparece cuando no hay reproductor), carátula, progreso, pausa/siguiente/reiniciar.
- **Agente (Claude Code)**: logo con anillo del % de la ventana de 5 h; aviso al terminar cada tarea y cuando
  necesita tu atención (punto naranja, que desaparece al contestar); clic para ver uso de 5 h y semanal, tokens por
  día, tokens de la sesión y tok/s.
- **Estante**: suelta archivos en la isla (se expande sola al arrastrar) y sácalos arrastrando.
- **Permisos de Claude Code desde la isla**: cuando Claude Code pide permiso, la isla se abre con el comando, archivo o
  URL que quiere usar y cuatro botones: *Permitir*, *Permitir siempre* (solo si Claude Code sugiere una regla concreta;
  nunca amplía permisos de forma genérica), *Denegar* y *En el terminal*. Se activa en Ajustes → *Contestar permisos
  desde la isla*, que añade un hook `PermissionRequest` a `~/.claude/settings.json` (con copia en
  `settings.json.freesla-backup`); reinicia las sesiones de Claude Code abiertas. Si Freesla no está abierto, no
  contestas a tiempo (30 s por defecto) o eliges *En el terminal*, Claude Code pregunta en el terminal como siempre.
  Las preguntas al usuario y la aprobación de planes (`AskUserQuestion`, `ExitPlanMode`) nunca se contestan desde aquí.
  Limitaciones de Claude Code: en **auto mode** el clasificador decide solo y el hook no se ejecuta (solo verás peticiones
  en modo normal/manual, o cuando auto mode no apruebe algo); en sesiones no interactivas (`claude -p`) no hay terminal
  donde contestar, así que *En el terminal* equivale a no aprobar. Si contestas en el terminal mientras la isla espera,
  la petición desaparece sola en cuanto Claude Code sigue adelante (necesita el hook `PostToolUse` de arriba).
- **AirDrop**: junto al estante hay una zona de AirDrop. Suelta archivos en ella (o arrástralos desde el estante) y
  se abre el selector de AirDrop del sistema para que elijas el dispositivo; un clic envía todo el estante, y cada
  archivo del estante tiene "Enviar por AirDrop" en su menú contextual. macOS no permite elegir el destinatario por
  código, por eso el selector es el del sistema.
- **Portapapeles**: historial de los últimos 10 textos copiados, en la franja inferior (iconos a la izquierda para
  alternar con el estante). Clic en uno para volver a copiarlo. Solo vive en memoria y se ignoran las copias que
  marcan los gestores de contraseñas.
- **Batería**: solo con la isla expandida. Al bajar del umbral (20 % por defecto, y de nuevo a la mitad) sin cargador, la isla se abre
  sola 10 s con el aviso en rojo.
- **Batería de dispositivos Bluetooth**: junto a la del Mac, hasta dos dispositivos (los de menos carga) con icono
  y porcentaje; el tooltip da el nombre y, en AirPods, izquierdo/derecho/estuche. Lee tres fuentes: el servicio
  estándar de batería BLE (CoreBluetooth: macOS pedirá permiso de Bluetooth la primera vez), el registro de IOKit
  (teclados, ratones, mandos), `system_profiler` (AirPods) y, para **auriculares Nothing / CMF**, su protocolo
  propio por RFCOMM (el de la app Nothing X; abre el canal, pide la batería y lo cierra, así que no bloquea a
  Nothing X). Un dispositivo que no publique su batería por ninguna de ellas no aparece. También avisa (isla abierta 10 s) al bajar del 20 % y del 10 %.
- **Temporizador / pomodoro**: tercera pestaña de la franja inferior (icono del cronómetro). Presets de enfoque y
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

1. Descarga `Freesla-0.4.0.dmg` desde [Releases](https://github.com/Sggz221/Freesla/releases) y ábrelo.
2. Arrastra `Freesla` a la carpeta `Applications` de la ventana (necesario para que el inicio automático sea fiable).
3. La app está firmada con un certificado de desarrollo, **no notarizada**, así que macOS la bloqueará la primera
   vez. Quita la cuarentena y ábrela:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Freesla.app
   open /Applications/Freesla.app
   ```

   (Alternativa: intenta abrirla, y luego *Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente*.)
4. Haz clic en el icono de Freesla de la barra de menús y activa **Abrir al iniciar sesión** si quieres.
5. Opcional, para el estado del agente: añade los hooks de Claude Code (ver [Requisitos](#requisitos-y-configuración)).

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
- **Estado del agente**: hooks en `~/.claude/settings.json` (`UserPromptSubmit`, `Stop`, `Notification` y
  `PostToolUse`) que escriben el evento en `~/Library/Application Support/Freesla/agent-events/`. `PostToolUse`
  es lo que quita el aviso de "necesita tu atención" cuando contestas y el agente sigue trabajando. Reinicia la
  sesión de Claude Code tras añadirlos. Cada hook usa el mismo comando:

  ```json
  { "type": "command", "command": "d=\"$HOME/Library/Application Support/Freesla/agent-events\"; mkdir -p \"$d\"; cat > \"$d/$(date +%s)-$$-$RANDOM.json\"" }
  ```

## Estructura

```
Freesla/
  App/        punto de entrada y AppDelegate (crea servicios y panel, detecta el ratón)
  Island/     vistas SwiftUI de la isla
  Panel/      NotchPanel (ventana flotante sobre el notch) y utilidades de pantalla
  Services/   música, uso de Claude, eventos del agente, estante
Design/       logos originales (blanco y negro)
```

## Créditos

- El protocolo RFCOMM de Nothing / CMF se ha reimplementado a partir de la documentación de ingeniería inversa de
  [BudsLink](https://github.com/maniacx/BudsLink), [ear-web](https://github.com/radiance-project/ear-web) y
  [earctl](https://github.com/DaanHessen/earctl).
