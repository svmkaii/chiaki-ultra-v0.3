#!/usr/bin/env bash
set -euo pipefail
[[ "${MSYSTEM:-}" == MINGW64 ]] || { echo 'Ouvre le terminal MSYS2 MINGW64 (pas UCRT64).'; exit 1; }
ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
SRC="$ROOT/upstream-v1.10.1"
OUT="$ROOT/portable"
if [[ -e "$OUT" || -L "$OUT" ]]; then
    echo 'Le dossier portable existe déjà. Déplace-le avant de reconstruire.' >&2
    exit 1
fi

pacman -S --needed --noconfirm git diffutils make unzip zip
packages=(ca-certificates gcc cmake curl fast_float fftw json-c libevent lcms2 libdovi
    meson miniupnpc nasm ninja openssl opus pkgconf protobuf python python-protobuf
    python-psutil python-glad python-jinja qt6-base qt6-declarative qt6-svg
    shaderc speexdsp spirv-cross vulkan vulkan-headers)
prefixed=()
for package in "${packages[@]}"; do
    prefixed+=("mingw-w64-x86_64-$package")
done
pacman -S --needed --noconfirm "${prefixed[@]}"

if [[ ! -e "$SRC" && ! -L "$SRC" ]]; then
    git clone --config core.autocrlf=false --branch v1.10.1 --depth 1 \
        https://github.com/chiaki-ng/chiaki-ng.git "$SRC"
fi
python "$ROOT/prepare.py" "$SRC"
cd "$SRC"
git -c core.autocrlf=false submodule update --init --recursive --depth 1 -- \
    test/munit third-party/nanopb third-party/jerasure third-party/gf-complete \
    third-party/curl third-party/cpp-steam-tools

export LIBPLACEBO_VERSION=3be579e6c7f6b421d9ac3ab4860edc437c50b3eb
scripts/build-libplacebo-windows.sh .
FF=ffmpeg-n9.0-latest-win64-gpl-shared-9.0
if [[ ! -f "$FF.zip" ]]; then
    curl --fail --location --retry 3 -o "$FF.zip.part" \
        "https://github.com/streetpea/FFmpeg-Builds/releases/download/latest/$FF.zip"
    mv -- "$FF.zip.part" "$FF.zip"
fi
echo "ebf76dbec4e697bd71390c9e448487580020d3854422ed13544992b245b5c249  $FF.zip" | sha256sum --check -
unzip -oq "$FF.zip"
for sub in bin include lib; do cp -a "$FF/$sub/." "/mingw64/$sub"; done
INSTALL_PREFIX=/mingw64 scripts/build-sdl2-compat.sh .
INSTALL_PREFIX=/mingw64 scripts/build-hidapi.sh .
cp /mingw64/lib/pkgconfig/sdl2-compat.pc /mingw64/lib/pkgconfig/sdl2.pc

cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCHIAKI_ENABLE_CLI=OFF
cmake --build build --config Release --target chiaki chiaki-unit
ctest --test-dir build -C Release --output-on-failure

# Publish the portable folder only after all the files have been deployed.
staging="$(mktemp -d "$ROOT/.portable.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
./scripts/deploy-windows-msys2.sh "$staging" build/gui/chiaki.exe \
    "$(cygpath -m "$SRC/build/third-party/cpp-steam-tools")" /mingw64 gui/src/qml
cp COPYING "$staging/COPYING"
mv -T -n -- "$staging" "$OUT"
if [[ -d "$staging" ]]; then
    echo 'Le dossier portable a été créé pendant la compilation.' >&2
    exit 1
fi
trap - EXIT
printf 'Build finished: %s\n' "$OUT/chiaki.exe"
