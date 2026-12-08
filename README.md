# zte-f50pro-spd-dump-mac

Native **macOS** build of [`spd_dump`](https://github.com/TomKing062/spreadtrum_flash) — a Spreadtrum/Unisoc BootROM (BROM) firmware dumper and flasher.

This build is verified against a **ZTE F50 Pro (MU3356, Unisoc T760, Android 15)**: a full 54,933,848,064-byte (51 GiB) `userdata` raw dump plus all 54 firmware partitions (~3.4 GB compressed) was completed on a 2015-era Intel Mac over pure BootROM (`dl_diag`), with no Windows SPD driver involved.

The point of this repo is not to fork the upstream project. It exists to ship **one working binary** that macOS users can drop in place, because the stock upstream macOS path does not work on this class of device.

---

## The problem this build solves

On macOS, a Unisoc device in download mode enumerates as a **CDC-ACM serial gadget**:

```
VID 0x1782 / PID 0x4d00   "Sprd Gadget Serial"
```

Apple's `AppleUSBACM` kernel driver claims the CDC interface first, so a naive libusb build gets `LIBUSB_ERROR_TIMEOUT` / `LIBUSB_ERROR_NOT_SUPPORTED` on every `libusb_control_transfer` and the device is unreachable.

This binary is built against **libusb 1.0.30**, whose Darwin backend includes USB device **capture / kernel-driver detach** (`libusb_detach_kernel_driver`, `darwin_capture_claim_interface`). That path takes the interface away from `AppleUSBACM` instead of silently failing. On modern macOS it requires **root privilege** (or the `com.apple.vm.device-access` entitlement), so **run it with `sudo`** unless the binary is entitled.

libusb is statically linked, so there is no dylib to ship and no `DYLD_*` juggling.

Verified working on:

- macOS 26.7.3, Intel Mac (the machine that completed the full backup)
- macOS 27.2.1, Apple M5 Max (smoke-tested: device opens, FDL handshake waits correctly)

---

## What's in this repo

```
spd_dump_mac        Universal Mach-O (x86_64 + arm64), ad-hoc signed
build_mac.sh        One-command reproducible build (fetches libusb, builds, signs)
src/                Unmodified upstream source (pinned commit) + build notes
README.md           This file
```

One self-contained binary at runtime: no dylibs, no Homebrew libusb, no extra frameworks (it links only `libxml2` and system frameworks that ship with macOS).

### Binary facts

| Property | Value |
|---|---|
| Format | Mach-O universal (x86_64 + arm64) |
| Size | 527 KiB |
| SHA-256 | `8ecca8fe217fc88c88ea0a59b2c8228861db2e18ba4b8c902300a2e2d329317e` |
| libusb | statically linked, **v1.0.30** (proven by API fingerprinting, see `src/BUILD_NOTES.md`) |
| Upstream source | TomKing062/spreadtrum_flash @ `5da19929`, **zero source patches** |
| Signing | ad-hoc (`codesign -s -`), required on Apple Silicon |
| Privileges | root (`sudo`) or `com.apple.vm.device-access` entitlement, to detach `AppleUSBACM` |

> The binary is ad-hoc signed **after** linking. An unsigned universal Mach-O built from upstream source is killed by the kernel (`SIGKILL`, exit 137) on Apple Silicon the moment it runs. Signing changes the SHA-256, so the hash above is the signed artifact; if you rebuild and re-sign, yours will differ. If you rebuild it yourself, you must re-sign it.

## Build from source

```bash
./build_mac.sh
```

That fetches libusb 1.0.30, builds it static for both architectures, compiles the pinned upstream source universal, ad-hoc signs, and smoke-tests. Verified: the output's exported symbol table (both slices) is **identical** to the shipped binary. Details, per-file SHA-256s, and the manual step-by-step are in [`src/BUILD_NOTES.md`](src/BUILD_NOTES.md).

---

## Quick start

```bash
chmod +x spd_dump_mac
xattr -d com.apple.quarantine spd_dump_mac 2>/dev/null || true

# confirm it runs and is waiting for a device
sudo ./spd_dump_mac
#   ver:232, sha1:5da19929d60296ed8ba69d28a67b1bb234607320
#   Waiting for dl_diag connection (30s)
#   libusb_open_device failed        <-- expected with nothing plugged in
```

Typical flow (put the device into download mode first, then run):

```bash
# 1) handshake + dump the whole partition table
sudo ./spd_dump_mac --wait 300 --kickto 2 \
    fdl fdl1-dl.bin 0x5500 fdl fdl2-dl.bin 0x9efffe00 \
    exec partition_list reset

# 2) one-shot raw dump of everything (userdata asks for an interactive "YES")
sudo ./spd_dump_mac --wait 300 --kickto 2 exec path ./backup r all_lite reset
```

`--kickto 2` selects the `boot_diag -> dl_diag` route used by this device family. If your device does not answer on that route, `--kick 2` / plain `--kick` may be needed — see the upstream README for the full option set.

### Restoring

`write_parts <dir>` writes a whole directory of images back:

```bash
sudo ./spd_dump_mac --wait 300 --kickto 2 exec blk_size 65535 write_parts ./backup reset
```

Upstream semantics worth knowing before you trust it with a brick:

- `write_parts` scans a directory, strips extensions, orders `misc` (slot detection) first, `splloader` early, and `super`/`metadata` last.
- `splloader` is written first on purpose — it is the recovery hook if the rest fails.
- `runtimenv` is erased only, never restored. `calinv` / `factorynv` are skipped by `load_partition`.
- A partition **table** is not a partition: if GPT is destroyed, `write_parts` alone will not fix it. Use `repartition <partition_*.xml>` (the table is dumped automatically as `partition_<epoch>.xml` on every session) before restoring.
- FDL2 sessions are reusable: if you omit `reset`, the process exits but the device stays in FDL2 and the next invocation can attach directly without a fresh handshake.

---

## Why `--kickto 2`

The device only exposes its BROM/U2S diag endpoint after a specific handshake route. `--kickto 2` is the `boot_diag -> dl_diag` route; it is the only route that worked reliably on this F50 Pro. Modes `0`/`1` time out or leave the device in a state where `dl_diag` never appears.

---

## Attribution & licensing

This binary is a build of **unmodified upstream source**. All credit for the protocol implementation goes upstream:

- **TomKing062/spreadtrum_flash** — https://github.com/TomKing062/spreadtrum_flash
  The actively maintained fork this binary is built from (adds `--kick`, `--kickto`, `write_parts`, `repartition`, partition XML dumping, and the modern Unisoc protocol work).
- **ilyakurdyukov/spreadtrum_flash** — https://github.com/ilyakurdyukov/spreadtrum_flash
  The original project TomKing062's fork descends from.
- **libusb** — https://github.com/libusb/libusb (statically linked; LGPL-2.1)

Upstream `TomKing062/spreadtrum_flash` ships **no license file** as of this writing; the original `ilyakurdyukov/spreadtrum_flash` is **Unlicense**. Because this repo redistributes a compiled binary of that source, treat it as **Unlicense / public domain to the extent the upstream permits**, and go read the upstream repositories before redistributing further. If you are the upstream author and want this binary taken down or the attribution changed, open an issue.

No source code in this repo is original work beyond the build/signing step.

---

## Related

- Toolkit / workflow notes for the same device: [`Tai1win10c/zte-f50pro-macos-toolkit`](https://github.com/Tai1win10c/zte-f50pro-macos-toolkit) (upstream toolkit this binary was validated against)
- F50 Pro hard-brick recovery discussion and partition maps live in that toolkit's documentation.

---

## Disclaimer

BootROM access is powerful and unfiltered: a wrong `erase_part`, `repartition`, or a power loss mid-write can permanently brick the device with no software recovery path. Everything here was validated on exactly one device (ZTE F50 Pro / MU3356). **Back up your GPT and `splloader` before you write anything.** Use at your own risk.
