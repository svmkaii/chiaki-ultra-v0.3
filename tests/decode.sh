#!/usr/bin/env bash
# Usage: bash tests/decode.sh <directory containing hevc.es>
set -euo pipefail
out="$(cd "$1" && pwd)"
cd "$(dirname "$0")/../upstream-v1.10.1"
mkdir -p "$out/native/chiaki"
git show HEAD:lib/include/chiaki/ffmpegdecoder.h > "$out/native/chiaki/ffmpegdecoder.h"
git show HEAD:lib/src/ffmpegdecoder.c > "$out/native/decoder.c"
g++ -std=c++20 -O3 -Ibuild/lib/include -Ilib/include -Igui/include $(pkg-config --cflags Qt6Core libplacebo) -c ../tests/device.cpp -o "$out/native/device.o"
flags=(-O3 -DNDEBUG -Ibuild/lib/include -Ilib/include ../tests/decode.c "$out/native/device.o" build/gui/libplacebo-libav-impl.a $(pkg-config --libs Qt6Core libplacebo) -lstdc++ -lavformat build/lib/libchiaki.a build/third-party/libjerasure.a build/third-party/libgf_complete.a build/third-party/curl/lib/libcurl.a -lidn2 -lbcrypt -lz -lnghttp2 -lpsl -lssh2 -ladvapi32 -lcrypt32 -liphlpapi -lwsock32 -lavcodec -lavutil -lpsapi -lws2_32 -lcrypto)
gcc -I"$out/native" "$out/native/decoder.c" "${flags[@]}" -o "$out/native/v01.exe"
gcc -DMEASURE lib/src/ffmpegdecoder.c "${flags[@]}" -o "$out/native/v02.exe"
if [[ ${SOAK:-0} == 1 ]]; then
    echo 'version,format,index,wall_us,frames,lost,cpu_us,working_bytes' > "$out/soak.csv"
    for v in v01 v02; do
        ULTRA_SOAK=1 "$out/native/$v.exe" "$out/hevc.es" vulkan "$v" >> "$out/soak.csv"
    done
    exit 0
fi
echo 'version,format,index,wall_us,frames,lost,cpu_us,working_bytes' > "$out/decode.csv"
for hw in vulkan d3d11va cpu; do
    for v in v01 v02 v02 v01 v01 v02; do
        "$out/native/$v.exe" "$out/hevc.es" "$hw" "$v" >> "$out/decode.csv"
    done
done
wc -l "$out/decode.csv"
