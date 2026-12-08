#!/bin/zsh
# Build spd_dump_mac (universal) from the pinned upstream source in ./src
# against a static libusb 1.0.30. Run from the repo root:  ./build_mac.sh
set -e

SRC_DIR="${0:A:h}/src"
WORK="${0:A:h}/_build"
LIBUSB_VER=1.0.30
LIBUSB_URL="https://github.com/libusb/libusb/releases/download/v${LIBUSB_VER}/libusb-${LIBUSB_VER}.tar.bz2"

mkdir -p "$WORK" && cd "$WORK"

echo "==> [1/4] fetch libusb ${LIBUSB_VER}"
[ -f libusb.tar.bz2 ] || curl -L -o libusb.tar.bz2 "$LIBUSB_URL"
[ -d libusb-src ] || { mkdir libusb-src && tar xjf libusb.tar.bz2 -C libusb-src --strip-components=1; }
cp libusb-src/libusb/libusb.h ./libusb.h   # staged as libusb-1.0/libusb.h below

echo "==> [2/4] build static libusb (arm64 + x86_64)"
for arch in arm64 x86_64; do
  ( cd libusb-src && make clean >/dev/null 2>&1 || true
    ./configure --host=${arch}-apple-darwin CC="clang -arch $arch" \
        CFLAGS="-mmacosx-version-min=12.0 -O2" --disable-shared --enable-static >/dev/null
    make -j && cp libusb/.libs/libusb-1.0.a "${WORK}/libusb_${arch}.a" ) || exit 1
done
lipo -create "libusb_arm64.a" "libusb_x86_64.a" -output libusb_uni.a
mkdir -p inc/libusb-1.0 && cp libusb-src/libusb/libusb.h inc/libusb-1.0/libusb.h

echo "==> [3/4] compile spd_dump (universal)"
printf '#define GIT_VER "232"\n#define GIT_SHA1 "5da19929d60296ed8ba69d28a67b1bb234607320"\n' > GITVER.h
clang -O2 -Wall -Wextra -std=c99 -pedantic -Wno-unused -DUSE_LIBUSB=1 \
    -I"$WORK/inc" -I"$WORK" -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 \
    "$SRC_DIR/spd_dump.c" "$SRC_DIR/common.c" "$WORK/libusb_uni.a" -lxml2 \
    -framework IOKit -framework CoreFoundation -framework Security -framework AppKit \
    -o "$WORK/spd_dump_mac"

echo "==> [4/4] ad-hoc sign (required on Apple Silicon) + smoke test"
codesign --force --sign - "$WORK/spd_dump_mac"
"$WORK/spd_dump_mac" 2>&1 | head -1 || true

echo "Done: $WORK/spd_dump_mac"
echo "sha256: $(shasum -a 256 "$WORK/spd_dump_mac" | cut -d' ' -f1)"
