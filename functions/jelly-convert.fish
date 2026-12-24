function jelly-convert --description 'Convierte videos a Firestick Direct Play compatible MP4'
    set TARGET_DIR $argv[1]
    if test -z "$TARGET_DIR"
        set TARGET_DIR (pwd)
    end

    set EXTENSIONS mkv mp4 avi mov
    echo "🔍 Buscando videos en: $TARGET_DIR"

    for file in (fd . "$TARGET_DIR" -t f)
        set ext (string split -r -m1 . $file)[2]
        set base (string split -r -m1 . $file)[1]

        if contains $ext $EXTENSIONS
            if string match -q "*_tmp*" $file; continue; end

            # 1. Obtener metadatos en formato JSON
            set -l json_data (ffprobe -v quiet -print_format json -show_streams "$file")
            
            # 2. Extraer información con jq
            set -l v_codec (echo $json_data | jq -r '.streams[] | select(.codec_type=="video") | .codec_name' | head -n 1)
            set -l v_height (echo $json_data | jq -r '.streams[] | select(.codec_type=="video") | .height' | head -n 1)
            set -l v_pix_fmt (echo $json_data | jq -r '.streams[] | select(.codec_type=="video") | .pix_fmt' | head -n 1)
            set -l v_profile (echo $json_data | jq -r '.streams[] | select(.codec_type=="video") | .profile' | head -n 1)
            set -l a_codec (echo $json_data | jq -r '.streams[] | select(.codec_type=="audio") | .codec_name' | head -n 1)
            set -l a_channels (echo $json_data | jq -r '.streams[] | select(.codec_type=="audio") | .channels' | head -n 1)
            set -l subtitle_count (echo $json_data | jq -r '[.streams[] | select(.codec_type=="subtitle")] | length')

            # Validar v_height (evita errores si es nulo)
            if test "$v_height" = "null" -o -z "$v_height"
                set v_height 0
            end

            set -l needs_conv false
            set -l ffmpeg_params # Lista para acumular parámetros

            # 3. Lógica de Video: decide si need re-encode
            set -l v_needs_reencode false
            if test "$v_codec" != "h264"
                set v_needs_reencode true
            end
            if test "$v_pix_fmt" != "yuv420p"
                set v_needs_reencode true
            end
            if string match -q "*10*" -- "$v_profile"; or string match -q "*4:2:2*" -- "$v_profile"; or string match -q "*4:4:4*" -- "$v_profile"
                set v_needs_reencode true
            end
            if test "$v_height" -gt 1080
                set v_needs_reencode true
            end

            if test "$v_needs_reencode" = "true"
                set needs_conv true
                if test "$v_height" -gt 1080
                    set -a ffmpeg_params -vf "scale=-1:1080"
                end
                set -a ffmpeg_params -c:v libx264 -crf 20 -preset fast -pix_fmt yuv420p
            else
                set -a ffmpeg_params -c:v copy
            end

            # 4. Lógica de Audio: decide si need re-encode
            set -l a_needs_reencode false
            if test "$a_codec" != "aac"
                set a_needs_reencode true
            end
            if test "$a_channels" = "null" -o -z "$a_channels"
                set a_channels 0
            end
            if test "$a_channels" -gt 2
                set a_needs_reencode true
            end

            if test "$a_needs_reencode" = "true"
                set needs_conv true
                set -a ffmpeg_params -c:a aac -b:a 160k -ac 2
            else
                set -a ffmpeg_params -c:a copy
            end

            # 5. Check if subtitles and extension
            set -l ext_lower (string lower $ext)
            if test "$ext_lower" != "mp4"
                set needs_conv true
            end
            if test "$subtitle_count" -gt 0
                set needs_conv true
            end

            # 6. Procesamiento
            if test "$needs_conv" = "true"
                echo "🍿 Procesando: $file (V: $v_codec @ {$v_height}p/$v_pix_fmt, A: $a_codec, Subs: $subtitle_count)"
                set temp_file "$base"_tmp.mp4
                
                # Ejecución de ffmpeg - mapear solo video y audio, sin subtitles
                ffmpeg -v quiet -stats -i "$file" \
                    -map 0:v:0 -map 0:a? \
                    -map_metadata 0 \
                    $ffmpeg_params \
                    -movflags +faststart \
                    -y "$temp_file"

                if test $status -eq 0
                    echo "✅ Éxito. Reemplazando original..."
                    rm "$file"
                    mv "$temp_file" "$base.mp4"
                else
                    set_color red
                    echo "❌ Error en $file. Manteniendo original."
                    set_color normal
                    rm -f "$temp_file"
                end
            else
                set_color cyan
                echo "✨ Omitido: $file ya cumple los requisitos."
                set_color normal
            end
        end
    end
    echo "🏁 ¡Proceso completado!"
end