# tp370ql_recovery — reinstall Windows on an ASUS NovaGo TP370QL

The ASUS NovaGo TP370QL (Snapdragon 835, Windows 10 on ARM, 2017–18) has no recovery image you can
download. ASUS Cloud Recovery doesn't run on ARM, and the stock Windows installer fails on this
machine. This project builds a USB stick that **wipes the internal drive and installs Windows 10 Pro
22H2 ARM64 with the NovaGo drivers by itself.** You build it on **macOS or Linux**; you don't need a
Windows PC.

> ⚠️ The stick **erases the whole internal drive** without asking. Get your files off first (see
> [Rescue files first](#rescue-files-first)).

## Common reasons a NovaGo stops booting

* **An expired Windows Insider build.** Insider builds stop working on a fixed date. The Boot
  Manager then shows `\windows\system32\winload.efi`, status **`0xc0000605`**, "A component of the
  operating system has expired". Disabling Secure Boot only gets you as far as a blank light-blue
  screen. Many NovaGos were enrolled in Insider and never left it, so this is a likely cause.
* **A broken update or corrupted boot files.** You get "Automatic Repair" or a blue recovery
  screen. Try WinRE first: power off three times at the ASUS logo, then go to *Advanced options*
  and try Startup Repair, Uninstall Updates, or Reset this PC → Cloud download.
* **A BitLocker recovery screen after changing Secure Boot or the firmware.** Get the key from
  https://aka.ms/myrecoverykey, or choose Skip if you're going to reinstall anyway.
* **No BDS menu at all** (Power + Volume Up shows nothing). This is hardware, the battery or the
  firmware, and this stick can't fix it. Charge it for an hour, then hold Power for 30 seconds.

If WinRE's *Reset this PC* works, use that. Use this stick when nothing else boots.

## What you need

* A NovaGo TP370QL, with the charger plugged in
* A USB stick of 8 GB or more (it is erased)
* A Mac or Linux PC with about 10 GB free, plus `curl`, `python3` and `wimlib-imagex`:
  * macOS: `brew install wimlib`
  * Debian/Ubuntu: `sudo apt install wimtools curl python3`
* About 30 minutes for the download and build, and 20–30 minutes for the install

## 1. Build the stick

```sh
git clone https://github.com/mist64/tp370ql_recovery
cd tp370ql_recovery
./novago-usb.sh            # -> out/usb/  (about 4.2 GB)
```

The script:

1. downloads Windows 10 22H2 ARM64 (build 19045.3803, en-us, 3.4 GB) from Microsoft's own servers
   and checks Microsoft's SHA-1
2. checks `drivers/` (see [drivers/README.md](drivers/README.md))
3. builds the installer boot image (`sources/boot.wim`) from Microsoft's image, adding the NovaGo
   drivers and a launcher that starts `\novago\install.cmd` instead of Windows Setup
4. writes Windows 10 Pro to `sources/install.esd` and the drivers to `\novago\drivers`

Then copy `out/usb` to the stick. It must be **GPT + FAT32**, because ARM UEFI can't boot NTFS.
Find the stick's device name first and double-check it: everything on it is erased.

**macOS** (`diskutil list external physical`, stick = `diskN`):

```sh
diskutil unmountDisk force diskN
diskutil eraseDisk FAT32 NOVAGO GPT diskN &&
touch /Volumes/NOVAGO/.metadata_never_index &&
cp -R out/usb/ /Volumes/NOVAGO/ &&
diskutil unmountDisk force diskN &&
diskutil eject diskN
```

(`.metadata_never_index` keeps Spotlight off the stick. Without it, Spotlight blocks the eject.)

**Linux** (`lsblk`, stick = `/dev/sdX`):

```sh
sudo parted -s /dev/sdX mklabel gpt mkpart NOVAGO fat32 1MiB 100% &&
sudo mkfs.vfat -F32 -n NOVAGO /dev/sdX1 &&
sudo mount /dev/sdX1 /mnt &&
sudo cp -r out/usb/. /mnt/ &&
sudo umount /mnt
```

## 2. Install

1. Plug the stick into the NovaGo's USB-A port.
2. Hold **Power + Volume Up** to open the BDS menu. Choose **Disable Secure Boot**, then
   **Boot USB First**, then **Shutdown**.
3. Power on. A command window shows the progress:
   * `[1/4]` wipes disk 0 (the internal drive) and partitions it
   * `[2/4]` applies Windows (15–30 minutes, and the progress may pause)
   * `[2b/4]` adds the NovaGo drivers
   * `[3/4]` writes the boot files
   * `[4/4]` powers off by itself
4. **Remove the stick**, then power on. You get "Getting devices ready", then the Windows setup
   screens ("Let's start with region").

Before it changes anything, the installer checks that disk 0 is not a USB drive and is at least
50 GB. If either check fails, it stops.

## 3. After the install

* **Turn Secure Boot back on.** In the BDS menu, choose Enable Secure Boot, and turn Boot USB First
  off. Do this before you sign in with a Microsoft account: Windows turns on device encryption
  (BitLocker) then, and changing Secure Boot afterwards triggers the recovery-key screen.
* Windows Update keeps you on 22H2. Windows 11 24H2 and later don't boot on the Snapdragon 835
  (see [OS notes](#os-notes)).
* Activation: the NovaGo's firmware holds a Windows 10 Pro (Pro in S mode) key, and Windows usually
  activates automatically once it's online.

## If something goes wrong

* **The stick doesn't boot:** check that Secure Boot is off and Boot USB First is on, and try the
  other port. The stick must be GPT + FAT32 and contain `\efi\boot\bootaa64.efi`.
* **The installer stops with an error:** the window stays open. To retry, type
  `<stick>:\novago\install.cmd` (the drive letter is shown at the top). To power off, type
  `wpeutil shutdown`.
* **An error after the first boot** (for example, "Windows could not configure ... hardware"): don't
  click OK. Press **Shift+F10**, plug in the stick and run `D:\novago\getlogs.cmd` (try E:, F: and
  so on if D: is wrong). It copies the setup logs to `\logs2` on the stick. Open an issue and
  attach them.

## How it works, and why

What this machine needs, as found on a real TP370QL:

* **Drivers must be added with DISM, not loaded at runtime.** The platform drivers include HAL
  extensions that must be present at boot. Loading them later with `drvload` crashes the machine.
  DISM doesn't run on macOS or Linux, so `overlay/novago-pe-overlay.tar.xz` records what DISM
  changed in Microsoft's boot image:
  * which `drivers/` file was copied to which path (261 files, each checked by SHA-256)
  * 4 KB block patches for the three registry hives DISM modifies (1.4 MB)

  The patches apply only on top of Microsoft's original hives, and the result is checked by
  SHA-256. The output is byte-identical to a DISM-made image. The overlay contains no Microsoft or
  driver binaries.
* **Windows Setup is not used.** It treats the USB stick as the system disk and fails with "could
  not prepare the computer to boot into the next phase". Instead, `install.cmd` partitions the disk
  with `diskpart` and applies the image with `dism /Apply-Image /Verify`.
* **`bcdboot` is not used.** Its firmware NVRAM write hangs on this machine and ends in a
  DPC_WATCHDOG_VIOLATION blue screen. Instead, `fixboot.cmd` copies the boot files and builds the
  BCD with `bcdedit /store`, relying on the UEFI fallback path `\EFI\Boot\bootaa64.efi`. It also
  marks the store as the system store (`Description\System` and `TreatAsSystem` = 1). Without that,
  first boot fails with "Windows could not configure one or more system components to run on this
  computer's hardware" (`BCD: File is not system store`).
* **The install ends with a clean shutdown.** A crash right after applying the image left corrupted
  files on disk.

Rebuilding the overlay (maintainers only; needs a Windows machine or VM for DISM):

```sh
wimlib-imagex export <esd> 3 orig.wim --boot          # Microsoft's "Windows Setup" image
# copy orig.wim to Windows, then: dism /Add-Driver /Image:<mount> /Driver:<pe drivers> /Recurse
tools/make-overlay.py orig.wim 1 injected.wim 1 drivers overlay/novago-pe-overlay.tar.xz
```

## Rescue files first

If the old Windows still has files you need:

* If it fails with **winload.efi `0xc0000605`** ("A component of the operating system has
  expired"), it's an expired **Windows Insider build**. On the stick, rename
  `novago/install.cmd` to `install.cmd.off`. The stick then boots to a command prompt and does
  nothing else. Set the clock back with `date 01-01-2021`, then type `wpeutil reboot`, remove the
  stick and boot the old Windows once.
* Or, from that same prompt (with `install.cmd` renamed), copy files off: run `notepad`, and use File → Open as a file manager to copy
  to a second stick. BitLocker-encrypted drives need the recovery key
  (https://aka.ms/myrecoverykey, then `manage-bde -unlock C: -RecoveryPassword <key>`).
* If the BDS menu (Power + Volume Up) doesn't appear at all, the fault is in the hardware or
  firmware, and no USB stick will help.

## OS notes

* **Windows 10 22H2** is the newest Windows the TP370QL runs officially. Support ended in October
  2025, so it no longer gets regular security updates.
* **Windows 11:** 21H2–23H2 reportedly run with the same drivers. **24H2 and later don't boot**,
  because they need CPU instructions newer than the Snapdragon 835's ARMv8.0.
* **Linux:** Linaro's aarch64-laptops project booted Ubuntu on this machine, but without Wi-Fi,
  touchpad or GPU support.

## Credits and licenses

* This project's scripts and docs are under the [MIT License](LICENSE). It doesn't cover
  `drivers/` or Windows.
* Drivers: [jakibaki/novago-driver-dump](https://github.com/jakibaki/novago-driver-dump). The
  copy in `drivers/` is unmodified; see [drivers/README.md](drivers/README.md). The drivers belong
  to their vendors (Qualcomm, ASUS and others).
* Windows is downloaded from Microsoft at build time and is not included in this repo. You need a
  valid licence; the NovaGo comes with one.
* Background: [jackdan93/asus-novago-recovery-guide](https://github.com/jackdan93/asus-novago-recovery-guide)
  (a Windows/DISM-based guide).
* The research, debugging on real hardware, scripts and this README were done with
  [Claude Code](https://claude.com/claude-code) (Anthropic).
