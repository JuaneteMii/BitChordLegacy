# BitChord Legacy (iOS 12.0+)

Cliente nativo de música en **UIKit (Swift)** inspirado en BitChord / Apple Music, diseñado específicamente para funcionar desde **iOS 12.0** hasta las versiones actuales de iOS (compatible con **AppSync**, **TrollStore** y Sideloadly).

## Características
- **Compatible con iOS 12.0+ (arm64):** 100% UIKit sin SwiftUI ni APIs exclusivas de iOS 13–18.
- **YouTube Music en alta calidad:** Inicio, búsqueda (canciones, álbumes, artistas, playlists), cola automática (Up Next) y resolución de audio AAC de alta calidad.
- **Servidores y Addons Lossless (estilo BitChord):** Soporte en **Ajustes → Servidores y Addons** para:
  - Addons compatibles con BitChord (`manifest.json`)
  - Servidores **Subsonic / Navidrome** (FLAC / Lossless directo)
  - Servidores JSON/HTTP personalizados
- **Reproductor completo:** Audio en segundo plano, controles en pantalla de bloqueo, AirPlay, letras sincronizadas (LRCLIB), cola editable, favoritos, playlists locales y descargas offline.

## Cómo generar el `.ipa` sin instalar Xcode (GitHub Actions)
1. Crea un repositorio nuevo en tu cuenta de GitHub (público o privado).
2. Sube esta carpeta al repositorio (`main`).
3. Ve a la pestaña **Actions** en GitHub → selecciona **Build iOS 12+ IPA** (se ejecuta automáticamente al hacer `push`).
4. Al terminar (~2 minutos), descarga el archivo **`BitChordLegacy-iOS12-IPA`** en la sección **Artifacts**.
5. Instala el `.ipa` en tu iPhone/iPad con **TrollStore**, **AppSync** (Filza/Sileo) o **Sideloadly**.
