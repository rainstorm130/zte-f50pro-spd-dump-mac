# Build from source (macOS)

This directory contains the **unmodified upstream source** of
[TomKing062/spreadtrum_flash](https://github.com/TomKing062/spreadtrum_flash) at commit
`5da19929d60296ed8ba69d28a67b1bb234607320` ("a fix for 9820e/9832e custom_exec", 2026-10-12),
which is exactly what the shipped `spd_dump_mac` binary was built from (the binary prints
`ver:232, sha1:5da19929…` — 232 = commit count, sha1 = this commit).

| File | Upstream SHA-256 |
|---|---|
| `spd_dump.c` | `539116f43bfdbafb37a4879e3d0754eeda30855b5ef2dd57894f4d5b562dfb57` |
| `common.c` | (pinned tree) |
| `common.h` | (pinned tree) |
| `spd_cmd.h` | (pinned tree) |
| `Makefile` | (pinned tree, Linux-oriented — see below) |

Verification method: the shipped binary's exported symbol table (arm64 + x86_64 slices)
is **identical** to a fresh build from this tree linked against libusb v1.0.30 static
archives — zero symbols differ in either direction.

## What the shipped binary was built against

- **libusb v1.0.30** (2026-05-17, static, LGPL-2.1) — proven by symbol fingerprinting:
  the binary exports `libusb_get_device_string` / `libusb_get_session_data` /
  `libusb_endpoint_set_raw_io` / `libusb_get_max_raw_io_transfer_size` /
  `libusb_get_ssplus_usb_device_capability_descriptor` — an API set that exists only in
  ≥ v1.0.30 — and does *not* export `libusb_get_config_string`, which was added to
  libusb master on 2026-07-16 (post-release). The AppleUSBACM bypass works because
  libusb ≥ 1.0.27's Darwin backend **captures** the interface (detach kernel driver)
  instead of failing; it needs **root or `com.apple.vm.device-access`**.
- **Toolchain**: Apple clang, `-mmacosx-version-min=12.0`, universal (`-arch arm64 -arch x86_64`).
  The shipped binary's LC_BUILD_VERSION says `sdk 12.0` + `ld 27037.1`, i.e. it was
  linked with an Xcode 14.x-era Command Line Tools / macOS 12 SDK — *not* this machine's
  current SDK (a same-symbols rebuild here stamps `sdk 27.2 / ld 27106.1`). Byte-for-byte
  reproduction requires that older SDK; functional reproduction does not.

## Reproduce (any Mac with Command Line Tools)

```bash
# 1) libusb 1.0.30 static, per architecture, then fuse
curl -LO https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2
tar xjf libusb-1.0.30.tar.bz2 && cd libusb-1.0.30

./configure --host=arm64-apple-darwin CC="clang -arch arm64" \
    CFLAGS="-mmacosx-version-min=12.0 -O2" --disable-shared --enable-static
make -j && cp libusb/.libs/libusb-1.0.a ../libusb_arm64.a && make clean

./configure --host=x86_64-apple-darwin CC="clang -arch x86_64" \
    CFLAGS="-mmacosx-version-min=12.0 -O2" --disable-shared --enable-static
make -j && cp libusb/.libs/libusb-1.0.a ../libusb_x64.a

lipo -create ../libusb_arm64.a ../libusb_x64.a -output ../libusb_uni.a
mkdir -p inc/libusb-1.0 && cp libusb/libusb.h inc/libusb-1.0/
cd ..

# 2) spd_dump itself (upstream Makefile targets Linux; use clang directly)
printf '#define GIT_VER "232"\n#define GIT_SHA1 "5da19929d60296ed8ba69d28a67b1bb234607320"\n' > GITVER.h
clang -O2 -Wall -Wextra -std=c99 -pedantic -Wno-unused -DUSE_LIBUSB=1 \
    -Ipath/to/inc -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 \
    spd_dump.c common.c path/to/libusb_uni.a -lxml2 \
    -framework IOKit -framework CoreFoundation -framework Security -framework AppKit \
    -o spd_dump_mac

# 3) unsigned binaries are SIGKILLed on Apple Silicon — ad-hoc sign
codesign --force --sign - spd_dump_mac
```

`libxml2` comes from the system (`/usr/lib/libxml2.2.dylib`), no extra install needed.
If you build on Apple Silicon only and don't need Intel Macs, drop the `-arch x86_64`
flag and the lipo step (build libusb for arm64 only).

The two-line `GITVER.h` stamp is what makes the binary print
`ver:232, sha1:5da19929…`; upstream's Makefile generates it from git metadata, which
a plain tarball download does not have.

## Patches

**None.** `src/spd_dump.c` here is byte-identical to upstream commit `5da19929`
(verified against `raw.githubusercontent.com` at that ref). The macOS compatibility is
entirely a property of the libusb version and link-time choices above, not of source
modifications.
