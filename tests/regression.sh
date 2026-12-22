#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
# From Sources after build.sh, pass the folder of bench.ps1 fixtures.
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
media="$(cd -- "$1" && pwd)"
cd "$root/upstream-v1.10.1"
tmp="$(mktemp -d "$root/tests/v031-XXXXXX")"
cflags=(-O3 -DNDEBUG -Ibuild/lib/include -Ilib/include)
libs=(build/lib/libchiaki.a build/third-party/libjerasure.a build/third-party/libgf_complete.a
      build/third-party/curl/lib/libcurl.a -lidn2 -lbcrypt -lz -lnghttp2 -lpsl -lssh2
      -ladvapi32 -lcrypt32 -liphlpapi -lwsock32 -lavcodec -lavutil -lws2_32 -lcrypto
      build/third-party/nanopb/libprotobuf-nanopb.a -ljson-c -lminiupnpc -levent -lopus)
for test in loss udp-burst; do
    gcc "${cflags[@]}" -Ilib/src "$root/tests/$test.c" "${libs[@]}" -o "$tmp/$test.exe"
    "$tmp/$test.exe"
done
gcc "${cflags[@]}" "$root/tests/packet-wrap.c" "${libs[@]}" -o "$tmp/wrap.exe"
"$tmp/wrap.exe"
g++ -std=c++20 "${cflags[@]}" -Igui/include $(pkg-config --cflags Qt6Core libplacebo) -c "$root/tests/device.cpp" -o "$tmp/device.o"
gcc "${cflags[@]}" "$root/tests/burst.c" "$tmp/device.o" build/gui/libplacebo-libav-impl.a $(pkg-config --libs Qt6Core libplacebo) -lstdc++ -lavformat "${libs[@]}" -o "$tmp/burst.exe"
for hw in cpu vulkan; do
    for codec in avc hevc; do
        for stride in 1 4 12; do
            "$tmp/burst.exe" "$media/$codec.es" "$codec" "$stride" "$hw"
        done
    done
done
