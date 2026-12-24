---
# jelly-convert

Función **fish** que convierte/remuxea vídeos de una carpeta a **MP4 con formatos garantizados para Direct Play en Firestick (Jellyfin)**, evitando que el servidor transcodifique.

## Qué es y por qué existe

Jellyfin transcodificaba los episodios (H.264 → HEVC vía VAAPI) y el Firestick se quedaba parado siempre en el mismo punto. La causa: un **subtítulo ASS incrustado marcado como `default`** que Jellyfin quemaba en servidor (burn-in → transcode obligatorio), y la salida transcodificada en **HEVC**, que el decodificador del Firestick no digiere bien.

`jelly-convert` fuerza que el fichero quede en un perfil que el Firestick reproduce **directamente**, sin transcode:
- Contenedor **MP4** con `+faststart`.
- Vídeo **H.264 8-bit 4:2:0 (`yuv420p`)**.
- Audio **AAC estéreo**.
- **Cero subtítulos embebidos**.

## Ficheros implicados

- `functions/jelly-convert.fish` — único fichero de la función.

## Cómo funciona

1. Recorre `TARGET_DIR` (o `pwd` si no se pasa) con `fd`, buscando `mkv/mp4/avi/mov`. Ignora ficheros que contengan `_tmp`.
2. Sondea cada fichero con `ffprobe -print_format json -show_streams` y extrae con `jq`: `codec_name`, `height`, `pix_fmt`, `profile` (vídeo); `codec_name`, `channels` (audio); número de streams de subtítulos.
3. **Decide re-encode de vídeo** si CUALQUIERA:
   - `codec_name != h264`
   - `pix_fmt != yuv420p`
   - `profile` contiene `10` (High 10), `4:2:2` o `4:4:4`
   - `height > 1080` → además aplica `-vf scale=-1:1080`
   En caso contrario: `-c:v copy`. Cuando re-encodea: `libx264 -crf 20 -preset fast -pix_fmt yuv420p`.
4. **Decide audio**: si `codec_name != aac` o `channels > 2` → `-c:a aac -b:a 160k -ac 2`. Si no → `-c:a copy`.
5. **`needs_conv`** = true si hay re-encode de vídeo o audio, O la extensión no es `mp4`, O hay subtítulos. Si nada aplica → "✨ Omitido".
6. Ejecuta `ffmpeg -i "$file" -map 0:v:0 -map 0:a? -map_metadata 0 <params> -movflags +faststart -y "$base_tmp.mp4"` y, si va bien, borra el original y renombra el temporal a `$base.mp4`.

Nota: `-map 0:a?` es opcional a propósito, para no abortar en ficheros sin pista de audio.

## Uso

```fish
jelly-convert [directorio]
```
Sin argumento usa el directorio actual.

## Decisiones de diseño

- **Tope de resolución 1080p**: se copia sin reescalar hasta 1080p inclusive; solo se reescala lo que supere 1080 (p. ej. 4K).
- **Remux rápido**: un MKV ya H.264/AAC compatible solo se remuxea a MP4 (copy de vídeo y audio) quitando subtítulos; sin pérdida y muy rápido.
- **Audio siempre estéreo** en re-encode, para evitar rechazos del Firestick con layouts multicanal.
- **Subtítulos se eliminan** (sin sidecar). Es intencional: en el fichero vienen como `default` y provocan el burn-in/transcode.

## Limitaciones y follow-ups

- El script **borra el original** y **pierde los subtítulos** de forma definitiva.
- La decisión de audio/`channels` mira solo la **primera** pista de audio; con ficheros multi-audio conviene revisar el comportamiento.
- No valida integridad del fichero (un fichero truncado se procesaría igual).

## Verificación

Probado con un banco sintético (fixtures en `/tmp/opencode/jellytest`) cubriendo: 720p H.264+AAC+ASS, 1080p H.264 sin reescalar, HEVC→H.264, H.264 10-bit sin audio, y 4K HEVC 5.1 → 1080p H.264 estéreo.