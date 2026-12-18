#!/bin/sh
# novago-usb.sh - build a self-installing Windows 10 USB stick for the
# ASUS NovaGo TP370QL (Snapdragon 835) on macOS or Linux. No Windows needed.
#
#   ./novago-usb.sh [OUTDIR]        (default OUTDIR: ./out/usb)
#
# Needs: curl, python3, wimlib-imagex   (brew install wimlib / apt install wimtools)
# Then copy OUTDIR to a GPT + FAT32 USB stick (>= 8 GB) - see README.md.
#
# What it does:
#  1. Downloads Microsoft's official Windows 10 22H2 ARM64 ESD (en-us, from the Media
#     Creation Tool catalog) and checks Microsoft's SHA-1.
#  2. Checks drivers/ (the NovaGo drivers, from jakibaki/novago-driver-dump) against a
#     hash over all its files.
#  3. Builds sources/boot.wim from the ESD's "Windows Setup" image plus the NovaGo
#     platform drivers exactly as DISM installs them: overlay/novago-pe-overlay.tar.xz
#     says which drivers/ file goes where and has block patches against Microsoft's own
#     registry hives (all verified by SHA-256).
#     It boots straight into \novago\install.cmd instead of Windows Setup, which can't
#     handle this machine.
#  4. Exports Windows 10 Pro to sources/install.esd and copies the full driver set to
#     \novago\drivers. install.cmd adds them to the installed Windows on the NovaGo.
set -eu

ROOT=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$ROOT/out/usb}
CACHE=$ROOT/build/cache
ESD_URL=http://dl.delivery.mp.microsoft.com/filestreamingservice/files/0796d7b4-b59c-4aac-9b29-64666728c3e3/19045.3803.231204-0204.22h2_release_svc_refresh_CLIENTCONSUMER_RET_A64FRE_en-us.esd
ESD_SHA1=21d0723b6c8e8be77e332aa44c77c9463ab66d6a
DRV=$ROOT/drivers
DRV_TREE_SHA256=99fe84209a6c4d1020221d8fa633d018ff3aff30cc2bb736d6a192343fdd366f
EDITION="Windows 10 Pro"

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
sha1()   { if command -v sha1sum >/dev/null; then sha1sum "$1"; else shasum -a 1 "$1"; fi | cut -d' ' -f1; }
if command -v sha256sum >/dev/null; then SHA256=sha256sum; else SHA256="shasum -a 256"; fi
crlf()   { sed 's/$/\r/' "$1" > "$2"; }
for t in curl python3 wimlib-imagex; do command -v $t >/dev/null || die "$t is required"; done
mkdir -p "$CACHE"

# --- 1. Windows ESD ---------------------------------------------------------------
ESD=$CACHE/win10_22h2_arm64_en-us.esd
if [ ! -f "$ESD.ok" ]; then
  say "Downloading Windows 10 22H2 ARM64 (3.4 GB) from Microsoft"
  curl -fL -C - -o "$ESD" "$ESD_URL"
  [ "$(sha1 "$ESD")" = "$ESD_SHA1" ] || die "ESD SHA-1 mismatch (delete $ESD and retry)"
  touch "$ESD.ok"
fi
echo "ESD OK ($ESD_SHA1)"

# --- 2. NovaGo drivers -------------------------------------------------------------
# hash over "sha256  ./path" lines of all files in the driver folders, sorted (= sha256sum/shasum format)
got=$(cd "$DRV" && find . -mindepth 2 -type f -print0 | LC_ALL=C sort -z | xargs -0 $SHA256 | $SHA256 | cut -d' ' -f1)
[ "$got" = "$DRV_TREE_SHA256" ] || die "drivers/ hash mismatch: $got"
echo "Drivers OK ($DRV_TREE_SHA256)"

# --- 3. USB tree + boot.wim ---------------------------------------------------------
say "Building $OUT"
rm -rf "$OUT"; mkdir -p "$OUT"
wimlib-imagex apply "$ESD" 1 "$OUT" --no-acls --quiet
rm -f "$OUT/sources/boot.wim"
wimlib-imagex export "$ESD" 3 "$OUT/sources/boot.wim" --boot --compress=LZX --quiet

STAGE=$CACHE/pe-stage; rm -rf "$STAGE"; mkdir -p "$STAGE"
python3 - "$ROOT/overlay/novago-pe-overlay.tar.xz" "$OUT/sources/boot.wim" "$STAGE" "$DRV" <<'PY'
import hashlib, json, os, struct, subprocess, sys, tarfile
ovl, wim, stage, drv = sys.argv[1:5]
tf = tarfile.open(ovl); man = json.load(tf.extractfile("manifest.json"))
H = lambda b: hashlib.sha256(b).hexdigest()
for path, f in man["files"].items():
    data = open(os.path.join(drv, f["src"]), "rb").read()
    assert H(data) == f["sha256"], path
    dst = stage + path; os.makedirs(os.path.dirname(dst), exist_ok=True); open(dst, "wb").write(data)
lst = stage + ".hives"; open(lst, "w").write("\n".join(man["hives"]) + "\n")
orig = stage + ".orig"
subprocess.run(["wimlib-imagex", "extract", wim, "1", "@" + lst, "--dest-dir=" + orig,
                "--preserve-dir-structure", "--no-acls", "--quiet"], check=True)
for path, h in man["hives"].items():
    hive = bytearray(open(orig + path, "rb").read())
    if H(hive) != h["orig_sha256"]:
        sys.exit(f"{path}: original hive differs from the expected one - wrong ESD?")
    p = tf.extractfile(h["patch"]).read()
    for i in range(0, len(p), 4100):
        off, = struct.unpack_from("<I", p, i); hive[off:off+4096] = p[i+4:i+4100]
    if H(hive) != h["new_sha256"]: sys.exit(path + ": patched hive hash mismatch")
    dst = stage + path; os.makedirs(os.path.dirname(dst), exist_ok=True); open(dst, "wb").write(hive)
for path in man["empty"]:
    dst = stage + path; os.makedirs(os.path.dirname(dst), exist_ok=True); open(dst, "wb").close()
print(f"overlay: {len(man['files'])} files + {len(man['hives'])} patched hives verified")
PY
crlf "$ROOT/pe/novago-start.cmd" "$STAGE/novago-start.cmd"
mkdir -p "$STAGE/Windows/System32"; crlf "$ROOT/pe/winpeshl.ini" "$STAGE/Windows/System32/winpeshl.ini"
echo "add $STAGE /" | wimlib-imagex update "$OUT/sources/boot.wim" 1 >/dev/null
wimlib-imagex optimize "$OUT/sources/boot.wim" --quiet
echo "boot.wim: NovaGo drivers + auto-install launcher added"

# --- 4. install.esd + drivers + scripts ------------------------------------------------
IDX=$(wimlib-imagex info "$ESD" | awk -v n="$EDITION" '/^Index:/{i=$2} /^Name:/{sub(/^Name: +/,""); if($0==n) print i}')
[ -n "$IDX" ] || die "$EDITION not in ESD"
say "Exporting $EDITION (index $IDX) to sources/install.esd"
rm -f "$OUT/sources/install.esd"
wimlib-imagex export "$ESD" "$IDX" "$OUT/sources/install.esd" --compress=LZMS --solid --quiet

mkdir -p "$OUT/novago/drivers"
cp -R "$DRV"/. "$OUT/novago/drivers/"
for f in install fixboot getlogs; do crlf "$ROOT/usb/$f.cmd" "$OUT/novago/$f.cmd"; done

# --- 5. checks ------------------------------------------------------------------------
[ -f "$OUT/efi/boot/bootaa64.efi" ] || die "efi/boot/bootaa64.efi missing"
[ -z "$(find "$OUT" -type f -size +4095M)" ] || die "a file is over 4 GB (FAT32 limit)"
say "Done: $OUT ($(du -sh "$OUT" | cut -f1))"
cat <<EOF
Copy it to a USB stick formatted GPT + FAT32, e.g.
  macOS (stick = diskN, see: diskutil list external physical):
    diskutil unmountDisk force diskN
    diskutil eraseDisk FAT32 NOVAGO GPT diskN &&
    touch /Volumes/NOVAGO/.metadata_never_index &&
    cp -R "$OUT"/ /Volumes/NOVAGO/ &&
    diskutil unmountDisk force diskN &&
    diskutil eject diskN
  Linux (stick = /dev/sdX, see: lsblk):
    sudo parted -s /dev/sdX mklabel gpt mkpart NOVAGO fat32 1MiB 100% &&
    sudo mkfs.vfat -F32 -n NOVAGO /dev/sdX1 &&
    sudo mount /dev/sdX1 /mnt &&
    sudo cp -r "$OUT"/. /mnt/ &&
    sudo umount /mnt
On the NovaGo: Power+VolUp -> BDS menu: Disable Secure Boot, Boot USB First. Boot the
stick; it installs by itself and powers off. Remove the stick, power on.
EOF
