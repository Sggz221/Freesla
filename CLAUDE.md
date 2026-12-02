# Freesla

App de macOS (Swift/SwiftUI) que convierte el notch en una "isla dinámica". Código y comentarios en español.
El usuario viene de .NET/C# y está aprendiendo Swift: al implementar, explica brevemente lo importante.

- Proyecto: `Freesla.xcodeproj` con carpeta sincronizada (`Freesla/`): los archivos nuevos entran solos en el target,
  no hay que tocar el proyecto.
- Aislamiento por defecto `MainActor` (`SWIFT_DEFAULT_ACTOR_ISOLATION`).
- Icono: Release usa `AppIcon` y Debug `AppIcon-Debug` (el mismo con una franja naranja "DEBUG", para distinguir la
  copia de Xcode de la instalada). Lo elige `ASSETCATALOG_COMPILER_APPICON_NAME` con `FREESLA_ICON_SUFFIX_<config>`.
  Si cambia el icono, regenera el de Debug: `swift scripts/make-debug-icon.swift`.
- Compilar para comprobar: `xcodebuild -scheme Freesla -configuration Debug build`
  (los avisos de SourceKit tipo "Cannot find X in scope" suelen ser del indexado; manda el resultado del build).
- Si añades algo que la app deja en disco o en la configuración de otra app, quítalo también en `Uninstaller`
  ("Desinstalar Freesla…") y en la sección *Uninstall* del README.
- Tests: `xcodebuild test -scheme Freesla -destination 'platform=macOS'` (Swift Testing, carpeta `FreeslaTests/`,
  también con ⌘U en Xcode). La app hace de anfitrión, pero con los tests no arranca nada (`AppDelegate.isRunningTests`):
  ni panel, ni adaptador de música, ni scripts de hooks. Los tests nunca tocan archivos reales del usuario: lo que lee o
  escribe en disco recibe una ruta temporal (p. ej. `AgentHookInstaller(kind:settingsURL:)`, `LogScanner(root:)`).
  Cuando la lógica depende de procesos o red, sepárala en un tipo puro que se pueda probar (`AdapterRestartPolicy`,
  `ClaudeUsageService.interpret`).
- **Idiomas** (`Freesla/Localizable.xcstrings`): inglés, español neutro (España y Latinoamérica) y `es-419` solo donde
  macOS usa otra palabra en Latinoamérica ("Configuración" en vez de "Ajustes"). Cualquier otro idioma ve inglés.
  - Los textos se escriben en el código en **español neutro** y son la clave del catálogo. Nada exclusivo de España
    (nada de "ratón", "ordenador", "fichero", "vale", "coger", vosotros): "puntero", "archivo", "hacer clic"…
  - En vistas SwiftUI (`Text("…")`, `Button("…")`…) el literal ya se traduce solo. Todo texto visible que viaje como
    `String` (errores, avisos de `NSAlert`, títulos, parámetros `String` de vistas propias) va con `String(localized: "…")`.
  - Cada clave nueva necesita su `en` y su `es` en el catálogo (y `es-419` si menciona Ajustes). Al compilar en Xcode
    aparecen solas, sin traducir; `LocalizationTests` falla hasta que se completan.
  - Probar un idioma: `xcodebuild test … -testLanguage en` (o `es`, `es-MX`), o en Xcode, esquema → Run → Options →
    App Language.
- Isla expandida = categorías (`Island/IslandCategory.swift`, vistas en `Island/Categories/`). Funciones nuevas van
  dentro de una categoría existente; no crear una categoría por función.
- Agentes de código (`Services/Agents/`): Claude Code y Codex usan el mismo sistema de hooks, así que el estado
  (`AgentEventWatcher`, por sesión) y los permisos (`PermissionService`) son comunes. Lo que cambia por agente va en
  `AgentKind`, su `AgentProvider` (uso) y `AgentHookInstaller` (dónde instalar los hooks). Los archivos que dejan
  los hooks llevan el agente delante del nombre (`codex-…json`).
- El uso de los agentes tiene tipos comunes (`Services/Agents/AgentUsage.swift`) y una sola vista para todos
  (`AgentUsageDetail`). Los límites (`UsageWindow`) son una lista con nombre y duración porque dependen del plan
  (Codex gratuito: una ventana de 30 días); nunca asumir que existen "5 h" y "semana".

## Hoja de ruta y tareas: Linear

La planificación hasta la 1.0 vive en Linear, no en este repositorio:
proyecto **Freesla 1.0** (`P-PRO-2`) del equipo **Projects**, issues `PRO-…`,
https://linear.app/projects-sggz221/project/freesla-10-7905987befdc

- Antes de proponer o empezar trabajo nuevo, consulta el proyecto (descripción, hitos e issues) por la integración de
  Linear. Las decisiones tomadas están en la descripción del proyecto.
- Cada hito es una versión (0.6, 0.7, 0.9, 1.0). Las issues sin hito son opcionales.
- Al empezar una issue, pásala a *In Progress*; al terminarla, a *Done* con un comentario que enlace el commit.
  Si surge trabajo nuevo, crea la issue en ese proyecto en vez de apuntarlo aquí.

## Cómo hacer una release

Versionado `0.x.0` (pre-lanzamiento): se sube el minor en cada release con novedades.

1. **Versión**: cambiar `MARKETING_VERSION` **y** `CURRENT_PROJECT_VERSION` en `Freesla.xcodeproj/project.xcproj`
   al mismo valor (p. ej. `0.6.0` → `0.7.0`). Sparkle decide si hay actualización comparando `CURRENT_PROJECT_VERSION`
   (`CFBundleVersion`): si no sube, las instalaciones no se actualizan.
2. **README**: actualizar el nombre del `.dmg` en *Instalación → Opción 1* (`Freesla-<versión>.dmg`) y la sección
   *Qué hace* si cambió algo visible.
3. **Commit y push** de la versión y el README a `main`:
   `git commit -m "Release <versión>"` y `git push origin main`.
4. **Instalador**: `./scripts/make-dmg.sh` compila en Release y deja `build/Freesla-<versión>.dmg`
   (toma la versión del `Info.plist` de la app compilada).
   - Requiere `brew install create-dmg`.
   - Usa Finder por AppleScript para colocar iconos y fondo: necesita sesión gráfica y que la terminal tenga permiso
     de Automatización (la primera vez macOS lo pide). Mientras corre se abre y cierra una ventana de Finder.
   - El fondo lo genera `scripts/make-dmg-background.swift` en cada ejecución.
   - Comprobar el resultado: `hdiutil verify build/Freesla-<versión>.dmg`.
5. **Tag y release en GitHub** (pre-release, **título y notas en inglés**, el `.dmg` como asset):
   ```sh
   git tag -a v<versión> -m "Freesla <versión>"
   git push origin v<versión>
   gh release create v<versión> build/Freesla-<versión>.dmg --prerelease \
     --title "Freesla <versión> (pre-release)" --notes-file <notes.md>
   ```
   Formato de las notas (en inglés desde la 0.9; las anteriores están en español): "What's new:" con una viñeta por
   funcionalidad (**name in bold**: qué hace y dónde se activa) y, al final, la nota de que la app no está notarizada:
   after moving it to /Applications, run `xattr -dr com.apple.quarantine /Applications/Freesla.app` (only for a fresh
   install: Sparkle updates don't need it). Las mismas notas van al appcast (paso 6) y las ve el usuario en el aviso
   de actualización.
6. **Feed de actualizaciones** (Sparkle), **después** de subir el `.dmg` a la release (si no, las instalaciones
   intentarían descargar un archivo que aún no existe):
   ```sh
   ./scripts/make-appcast.sh <versión> <notas.md>
   git add appcast.xml && git commit -m "Appcast <versión>" && git push origin main
   ```
   El script firma el `.dmg` con la clave EdDSA privada del Llavero («Private key for signing Sparkle updates»)
   y añade la versión a `appcast.xml`, que la app lee de `main` (`SUFeedURL`). Las notas van en el aviso de
   actualización. **La clave privada no está en el repo**: sin ella no se puede publicar ninguna actualización.
   Guarda una copia fuera del Mac con `generate_keys -x <archivo>` (está en
   `DerivedData/…/SourcePackages/artifacts/sparkle/Sparkle/bin/`) y, en otro Mac, impórtala con `generate_keys -f`.

La app se firma con el certificado de desarrollo del equipo (firma automática de Xcode) y **no** se notariza.
