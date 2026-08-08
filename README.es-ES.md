

<a id="english"></a>

<p align="center">
  <img src="Assets/logo.png" width="150" alt="Logotipo de Purrcast">
</p>

<h1 align="center">Purrcast</h1>

<p align="center">
  Una grabadora de pantalla para la barra de menús de macOS — un gatito pixel atigrado<br>
  naranja que agarra una cámara de vídeo en el momento en que pulsas grabar, con <strong>auto-zoom</strong> incorporado<br>
  durante el renderizado, al estilo de Cap y Screen Studio.
</p>

<p align="center">
  <strong>Español</strong> · <a href="#traditional-chinese">繁体中文</a>
</p>

<p align="center">
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Última versión" src="https://img.shields.io/github/v/release/zhiii0x/purrcast?color=f97316"></a>
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Requiere macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-f97316"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nono.today"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="44" alt="Invítame a un café"></a>
</p>

<p align="center">
  <img src="Assets/states.png" width="640" alt="El gatito pixel atigrado en reposo, y grabando con su cámara de vídeo y un temporizador rojo de tiempo transcurrido">
</p>

Haz clic en el gato de la barra de menús, selecciona **Pantalla completa**, **Ventana** o una **Región**<br>
arrastrada, y graba. Cada clic que realices durante la grabación se registra como un fotograma clave; aplica<br>
**Auto-Zoom** después y cada uno se convierte en un zoom suave en la versión renderizada — el original permanece intacto. ¿Prefieres un zoom prolongado? Presiona<br>
**`⌃⌥Z`** durante la grabación para hacer zoom en tu cursor, presiona de nuevo para alejarlo.<br>
Todo — la captura, el renderizado con zoom, las exportaciones — se ejecuta **nativamente con<br>
ScreenCaptureKit**, directamente en tu Mac.

<p align="center"><sub>Anteriormente <strong>ScreenMac</strong> — renombrado a Purrcast (bundle id <code>nono.today.purrcast</code>).<br>
Las grabaciones existentes de <code>~/Movies/ScreenMac</code> se moverán a <code>~/Movies/Purrcast</code> automáticamente al primer lanzamiento.</sub></p>

---

## Inicio rápido

1. **[Descarga el `.dmg` más reciente](https://github.com/zhiii0x/purrcast/releases/latest)** → ábrelo → arrastra **Purrcast** a Aplicaciones. No lo ejecutes directamente desde la imagen de disco: macOS ejecuta las aplicaciones descargadas desde una copia temporal con nombre aleatorio, y una concesión de Grabación de Pantalla otorgada ahí se descarta en el próximo lanzamiento. (Purrcast lo detecta y ofrece moverse a sí mismo.)
2. Inicia **Purrcast** — vive en tu barra de menús. Haz clic en el icono del gato para abrir el panel, o presiona **`⌥⌘R`** desde cualquier lugar para comenzar a grabar la pantalla completa.
3. En tu primera grabación, macOS pedirá **Grabación de Pantalla** y **Micrófono**. Concede ambos, luego **cierra y relanza Purrcast** — el permiso de Grabación de Pantalla solo surte efecto después de un reinicio.

> Consejo: la tecla global predeterminada es **`⌥⌘R`**, pero es totalmente configurable en Ajustes ▸ Atajos, junto con la tecla de zoom manual (predeterminada **`⌃⌥Z`**).

**Documentación:** [Guía de inicio rápido](docs/quickstart.md) · [Manual de usuario](docs/manual.md)

Los DMGs de lanzamiento compilados mediante `Scripts/package.sh` con una identidad de Developer ID y un perfil de notario están firmados y notariados, por lo que Gatekeeper no genera advertencias.

---

## Por qué Purrcast

- **Auto-zoom, el movimiento distintivo.** Cada clic durante la grabación se convierte en un zoom suave — integrado al renderizar, sin tocar nunca el archivo sin procesar. Para un zoom más largo y deliberado, presiona **`⌃⌥Z`** para hacer zoom en el cursor y mantenerlo; presiona de nuevo para alejar.
- **Zoom Studio.** Un reproductor de vista previa con zoom en tiempo real con una línea de tiempo — puntos clicables más una banda de actividad fusionada y bloques de zoom manual — con edición por segmento (activar/escalar/mantener), luego renderiza con una barra de progreso.
- **Pantalla completa, Ventana o Región.** Elige una fuente desde el panel de la barra de menús; tu grabación más reciente aparece ahí mismo con acciones de Auto-Zoom / Editar / Finder.
- **Una tecla global (`⌥⌘R`, configurable)**, una cuenta regresiva opcional de 3-2-1 y un temporizador de grabación en vivo directamente en la barra de menús.
- **ScreenCaptureKit nativo.** El audio del sistema y el micrófono se capturan como pistas separadas — sin BlackHole, sin controlador de audio virtual.
- **Exporta MOV (HEVC), MP4 (H.264) o un GIF en bucle** (≤60 s) — todo a través de la misma canalización de renderizado consciente del zoom.
- **Interfaz en español / inglés**, cambiable en Ajustes, además de interruptores de fps/audio, afinamientos de zoom, atajos y ubicación de guardado.
- **Totalmente local.** Sin nube, sin cuenta, sin telemetría — las grabaciones se guardan en `~/Movies/Purrcast`.

---

## Capturas de pantalla

<table>
<tr>
<td width="50%" valign="top">
  <img src="Assets/logo.png" alt="Icono de la app Purrcast — un gatito pixel atigrado sosteniendo una cámara de vídeo">
  <p align="center"><em>El icono de la app — un gatito pixel atigrado con su cámara de vídeo</em></p>
</td>
<td width="50%" valign="top">
  <img src="Assets/states.png" alt="Estados: reposo vs. grabación">
  <p align="center"><em>Reposo vs. grabación (capturas reales de la UI próximamente)</em></p>
</td>
</tr>
</table>

---

## Cómo funciona

```
SCStream (screen + system audio + mic)  ──▶  AVAssetWriter  ──▶  Recording.mov
        │
        ├─ ClickLogger (global NSEvent monitor) ──▶ Recording.zoom.json
        │
        └─ ZoomRenderer (AVMutableVideoComposition,
                          exp-smoothed transform ramps) ──▶ Recording-zoomed.mov
```

- **Captura** — `SCStream` con un filtro de pantalla más las transmisiones `.audio` y `.microphone`, muxeadas directamente en un `.mov` respaldado por `AVAssetWriter`.
- **Registro de clics** — un monitor global `NSEvent` que marca la hora de cada clic como un fotograma clave normalizado en un archivo `*.zoom.json` contiguo a la grabación.
- **Renderizado de auto-zoom** — `ZoomRenderer` lee ese archivo contiguo y construye un `AVMutableVideoComposition` con rampas de transformación suavizadas exponencialmente en cada fotograma clave, produciendo un `*-zoomed.mov` separado.

> **La grabación sin procesar nunca contiene zoom.** El Auto-Zoom es una pasada de renderizado separada que activas después — abre el `*-zoomed.mov` para ver el efecto, y el original siempre está ahí si no te gusta.

---

## Compilar desde el código fuente

```sh
git clone https://github.com/zhiii0x/purrcast.git
cd purrcast
swift test              # run the unit tests (43 green)
./Scripts/bundle.sh      # dev build → build/Purrcast.app
open build/Purrcast.app
```

`Scripts/bundle.sh` firma la compilación de desarrollo con una identidadbr> **identidad Apple Development estable** para que los permisos de Grabación de Pantalla / Micrófono sobrevivan a cada recompilación (consultas las notas del desarrollador a continuación).

### Empaquetar una versión de lanzamiento

```sh
# ad-hoc, local:
Scripts/package.sh                             # -> dist/Purrcast.app

# Developer-ID signed + notarized + stapled, styled DMG:
SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE=... \
MAKE_DMG=1 VERSION=0.1.0 Scripts/package.sh    # -> dist/Purrcast-0.1.0.dmg
```

`Scripts/make-icons.py` genera el icono de la app, `Scripts/make-dmg.sh` el DMG de instalación con estilo, y `Scripts/make-readme-assets.swift` renderiza las imágenes anteriores.

<details>
<summary><strong>Notas del desarrollador: firma estable de TCC y banderas de depuración CLI</strong></summary>

**Por qué las concesiones de permiso solían desaparecer (y por qué ya no lo hacen).** macOS TCC vincula una concesión de Grabación de Pantalla / Micrófono al **Requisito Designado** de firma de código de la app — no al bundle id. Dos consecuencias:

1. La firma ad-hoc (`codesign -s -`) produce un nuevo `cdhash` en cada recompilación, que macOS trata como una app diferente e invalida silenciosamente la concesión. `bundle.sh` solo recurre a ad-hoc si no hay una identidad usable en el llavero.
2. **Las compilaciones de desarrollo y de lanzamiento deben firmarse con la misma identidad.** Firmar las compilaciones de desarrollo con un certificado Apple Development y las de lanzamiento con Developer ID crea *dos* identidades de TCC que ambas aparecen como "Purrcast" en Ajustes del Sistema. La interruptor parece activado, mientras que la compilación que realmente estás ejecutando no tiene ninguna concesión — y solicita permiso en cada inicio, sin importar cuántas veces la concedas. Por lo tanto, `bundle.sh` y `package.sh` firman ambas con `Developer ID Application`, con las mismas banderas de hardened-runtime y entitlements, de modo que una compilación de desarrollo es TCC-identica a una de envío.

Para inspeccionar a qué está realmente vinculada una concesión:

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
  "select service, hex(csreq) from access where client like '%purrcast%';"
# decode the blob → it names the exact certificate the grant was issued to
codesign -d -r- /Applications/Purrcast.app   # compare against the app's own DR
```

> `CGPreflightScreenCaptureAccess()` solo informa del estado real de la concesión cuando la app se inicia a través de **LaunchServices (`open`)** — ejecutar el binario directamente desde una terminal devuelve un falso negativo, así que no le confíes al depurar.

**Modos CLI**, útiles al iterar en la canalización de renderizado sin abrir la UI:

```bash
# Render auto-zoom for a recording without opening the UI
build/Purrcast.app/Contents/MacOS/Purrcast --zoom ~/Movies/Purrcast/Recording-XXXX.mov

# Report whether Screen Recording is granted (launch via `open` for a true result)
open -n build/Purrcast.app --args --check-permission --out /tmp/perm.txt && cat /tmp/perm.txt
```

</details>

---

## Hoja de ruta

1. **Superposición de webcam** (`AVCaptureSession`) con preajustes de fondo/márgenes
2. **Enlaces compartibles** para grabaciones finalizadas
3. **Mezcla de audio** — fusiona sistema + micrófono en una sola pista, con reducción de ruido
4. **Edición por arrastre en la línea de tiempo** — coloca y arrastra fotogramas clave de zoom manualmente directamente en la línea de tiempo de Zoom Studio

---

<a id="traditional-chinese"></a>

<p align="center">
  <img src="Assets/logo.png" width="150" alt="Logotipo de Purrcast">
</p>

<h1 align="center">Purrcast</h1>

<p align="center">
  Una grabadora de pantalla para la barra de menús de macOS — un gatito pixel atigrado<br>
  naranja que agarra una cámara de vídeo en el momento en que pulsas grabar, con <strong>auto-zoom</strong> incorporado<br>
  durante el renderizado, al estilo de Cap y Screen Studio.
</p>

<p align="center">
  <a href="#english">English</a> · <strong>Español</strong>
</p>

<p align="center">
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Última versión" src="https://img.shields.io/github/v/release/zhiii0x/purrcast?color=f97316"></a>
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Requiere macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-f97316"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nono.today"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="44" alt="Invítame a un café"></a>
</p>

<p align="center">
  <img src="Assets/states.png" width="640" alt="El gatito pixel atigrado en reposo, y grabando con su cámara de vídeo y un temporizador rojo de tiempo transcurrido">
</p>

Haz clic en el gato de la barra de menús, selecciona **Pantalla completa**, **Ventana** o una **Región**<br>
arrastrada, y graba. Cada clic que realices durante la grabación se registra como un fotograma clave; aplica<br>
**Auto-Zoom** después y cada uno se convierte en un zoom suave en la versión renderizada — el original permanece intacto. ¿Prefieres un zoom prolongado? Presiona<br>
**`⌃⌥Z`** durante la grabación para hacer zoom en tu cursor, presiona de nuevo para alejarlo.<br>
Todo — la captura, el renderizado con zoom, las exportaciones — se ejecuta **nativamente con<br>
ScreenCaptureKit**, directamente en tu Mac.

<p align="center"><sub>Anteriormente <strong>ScreenMac</strong> — renombrado a Purrcast (bundle id <code>nono.today.purrcast</code>).<br>
Las grabaciones existentes de <code>~/Movies/ScreenMac</code> se moverán a <code>~/Movies/Purrcast</code> automáticamente al primer lanzamiento.</sub></p>

---

## Inicio rápido

1. **[Descarga el `.dmg` más reciente](https://github.com/zhiii0x/purrcast/releases/latest)** → ábrelo → arrastra **Purrcast** a Aplicaciones. No lo ejecutes directamente desde la imagen de disco: macOS ejecuta las aplicaciones descargadas desde una copia temporal con nombre aleatorio, y una concesión de Grabación de Pantalla otorgada ahí se descarta en el próximo lanzamiento. (Purrcast lo detecta y ofrece moverse a sí mismo.)
2. Inicia **Purrcast** — vive en tu barra de menús. Haz clic en el icono del gato para abrir el panel, o presiona **`⌥⌘R`** desde cualquier lugar para comenzar a grabar la pantalla completa.
3. En tu primera grabación, macOS pedirá **Grabación de Pantalla** y **Micrófono**. Concede ambos, luego **cierra y relanza Purrcast** — el permiso de Grabación de Pantalla solo surte efecto después de un reinicio.

> Consejo: la tecla global predeterminada es **`⌥⌘R`**, pero es totalmente configurable en Ajustes ▸ Atajos, junto con la tecla de zoom manual (predeterminada **`⌃⌥Z`**).

**Documentación:** [Guía de inicio rápido](docs/quickstart.md) · [Manual de usuario](docs/manual.md)

Los DMGs de lanzamiento compilados mediante `Scripts/package.sh` con una identidad de Developer ID y un perfil de notario están firmados y notariados, por lo que Gatekeeper no genera advertencias.

---

## Por qué Purrcast

- **Auto-zoom, el movimiento distintivo.** Cada clic durante la grabación se convierte en un zoom suave — integrado al renderizar, sin tocar nunca el archivo sin procesar. Para un zoom más largo y deliberado, presiona **`⌃⌥Z`** para hacer zoom en el cursor y mantenerlo; presiona de nuevo para alejar.
- **Zoom Studio.** Un reproductor de vista previa con zoom en tiempo real con una línea de tiempo — puntos clicables más una banda de actividad fusionada y bloques de zoom manual — con edición por segmento (activar/escalar/mantener), luego renderiza con una barra de progreso.
- **Pantalla completa, Ventana o Región.** Elige una fuente desde el panel de la barra de menús; tu grabación más reciente aparece ahí mismo con acciones de Auto-Zoom / Editar / Finder.
- **Una tecla global (`⌥⌘R`, configurable)**, una cuenta regresiva opcional de 3-2-1 y un temporizador de grabación en vivo directamente en la barra de menús.
- **ScreenCaptureKit nativo.** El audio del sistema y el micrófono se capturan como pistas separadas — sin BlackHole, sin controlador de audio virtual.
- **Exporta MOV (HEVC), MP4 (H.264) o un GIF en bucle** (≤60 s) — todo a través de la misma canalización de renderizado consciente del zoom.
- **Interfaz en español / inglés**, cambiable en Ajustes, además de interruptores de fps/audio, afinamientos de zoom, atajos y ubicación de guardado.
- **Totalmente local.** Sin nube, sin cuenta, sin telemetría — las grabaciones se guardan en `~/Movies/Purrcast`.

---

## Capturas de pantalla

<table>
<tr>
<td width="50%" valign="top">
  <img src="Assets/logo.png" alt="Icono de la app Purrcast — un gatito pixel atigrado sosteniendo una cámara de vídeo">
  <p align="center"><em>El icono de la app — un gatito pixel atigrado con su cámara de vídeo</em></p>
</td>
<td width="50%" valign="top">
  <img src="Assets/states.png" alt="Estados: reposo vs. grabación">
  <p align="center"><em>Reposo vs. grabación (capturas reales de la UI próximamente)</em></p>
</td>
</tr>
</table>

---

## Cómo funciona

```
SCStream (screen + system audio + mic)  ──▶  AVAssetWriter  ──▶  Recording.mov
        │
        ├─ ClickLogger (global NSEvent monitor) ──▶ Recording.zoom.json
        │
        └─ ZoomRenderer (AVMutableVideoComposition,
                          exp-smoothed transform ramps) ──▶ Recording-zoomed.mov
```

- **Captura** — `SCStream` con un filtro de pantalla más las transmisiones `.audio` y `.microphone`, muxeadas directamente en un `.mov` respaldado por `AVAssetWriter`.
- **Registro de clics** — un monitor global `NSEvent` que marca la hora de cada clic como un fotograma clave normalizado en un archivo `*.zoom.json` contiguo a la grabación.
- **Renderizado de auto-zoom** — `ZoomRenderer` lee ese archivo contiguo y construye un `AVMutableVideoComposition` con rampas de transformación suavizadas exponencialmente en cada fotograma clave, produciendo un `*-zoomed.mov` separado.

> **La grabación sin procesar nunca contiene zoom.** El Auto-Zoom es una pasada de renderizado separada que activas después — abre el `*-zoomed.mov` para ver el efecto, y el original siempre está ahí si no te gusta.

---

## Compilar desde el código fuente

```sh
git clone https://github.com/zhiii0x/purrcast.git
cd purrcast
swift test              # run the unit tests (43 green)
./Scripts/bundle.sh      # dev build → build/Purrcast.app
open build/Purrcast.app
```

`Scripts/bundle.sh` firma la compilación de desarrollo con una **identidad Apple Development estable** para que los permisos de Grabación de Pantalla / Micrófono sobrevivan a cada recompilación (consultas las notas del desarrollador a continuación).

### Empaquetar una versión de lanzamiento

```sh
# ad-hoc, local:
Scripts/package.sh                             # -> dist/Purrcast.app

# Developer-ID signed + notarized + stapled, styled DMG:
SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE=... \
MAKE_DMG=1 VERSION=0.1.0 Scripts/package.sh    # -> dist/Purrcast-0.1.0.dmg
```

`Scripts/make-icons.py` genera el icono de la app, `Scripts/make-dmg.sh` el DMG de instalación con estilo, y `Scripts/make-readme-assets.swift` renderiza las imágenes anteriores.

<details>
<summary><strong>Notas del desarrollador: firma estable de TCC y banderas de depuración CLI</strong></summary>

**Por qué las concesiones de permiso solían desaparecer (y por qué ya no lo hacen).** macOS TCC vincula una concesión de Grabación de Pantalla / Micrófono al **Requisito Designado** de firma de código de la app — no al bundle id. Dos consecuencias:

1. La firma ad-hoc (`codesign -s -`) produce un nuevo `cdhash` en cada recompilación, que macOS trata como una app diferente e invalida silenciosamente la concesión. `bundle.sh` solo recurre a ad-hoc si no hay una identidad usable en el llavero.
2. **Las compilaciones de desarrollo y de lanzamiento deben firmarse con la misma identidad.** Firmar las compilaciones de desarrollo con un certificado Apple Development y las de lanzamiento con Developer ID crea *dos* identidades de TCC que ambas aparecen como "Purrcast" en Ajustes del Sistema. La interruptor parece activado, mientras que la compilación que realmente estás ejecutando no tiene ninguna concesión — y solicita permiso en cada inicio, sin importar cuántas veces la concedas. Por lo tanto, `bundle.sh` y `package.sh` firman ambas con `Developer ID Application`, con las mismas banderas de hardened-runtime y entitlements, de modo que una compilación de desarrollo es TCC-identica a una de envío.

Para inspeccionar a qué está realmente vinculada una concesión:

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
  "select service, hex(csreq) from access where client like '%purrcast%';"
# decode the blob → it names the exact certificate the grant was issued to
codesign -d -r- /Applications/Purrcast.app   # compare against the app's own DR
```

> `CGPreflightScreenCaptureAccess()` solo informa del estado real de la concesión cuando la app se inicia a través de **LaunchServices (`open`)** — ejecutar el binario directamente desde una terminal devuelve un falso negativo, así que no le confíes al depurar.

**Modos CLI**, útiles al iterar en la canalización de renderizado sin abrir la UI:

```bash
# Render auto-zoom for a recording without opening the UI
build/Purrcast.app/Contents/MacOS/Purrcast --zoom ~/Movies/Purrcast/Recording-XXXX.mov

# Report whether Screen Recording is granted (launch via `open` for a true result)
open -n build/Purrcast.app --args --check-permission --out /tmp/perm.txt && cat /tmp/perm.txt
```

</details>

---

## Hoja de ruta

1. **Superposición de webcam** (`AVCaptureSession`) con preajustes de fondo/márgenes
2. **Enlaces compartibles** para grabaciones finalizadas
3. **Mezcla de audio** — fusiona sistema + micrófono en una sola pista, con reducción de ruido
4. **Edición por arrastre en la línea de tiempo** — coloca y arrastra fotogramas clave de zoom manualmente directamente en la línea de tiempo de Zoom Studio
