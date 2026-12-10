# Android + iOS (HakiOS) dual boot on a Nothing Phone (1) with a U-Boot menu

```
/*
 * Your warranty is now void.
 *
 * I'm not responsible for bricked devices, dead SD cards,
 * thermonuclear war, or you getting fired because the alarm app failed. Please
 * do some research if you have any concerns about features included in this ROM
 * before flashing it! YOU are choosing to make these modifications, and if
 * you point the finger at me for messing up your device, I will laugh at you.
 */
```

This repo holds the small piece that makes the dual boot work for me: an APatch module that arms the U-Boot menu after every Android boot, with checks before it writes anything. It is NOT a full install guide for HakiOS. For the iOS side, follow the HakiOS fork guide for spacewar: https://github.com/xyz-sundram/hackios-xnu-kernel (HakiOS: https://github.com/oosexgang/hakios-xnu-kernel).

Tested on exactly one phone: Nothing Phone (1) (spacewar), bootloader unlocked, APatch 11289. Nothing here is proven on other devices or versions.

## WARNING

- You can brick the phone. Back up first. I am not responsible for what you do to your device.
- The module writes GPT slot flags (through the Android boot HAL) at every Android boot once armed. That is a partition-table write each time.
- You need an unlocked bootloader. Do not relock it. OTA updates are off in this setup.
- Wiping or rewriting partitions loses your data. Make a backup of the GPT head and of boot_a/boot_b before anything else (see below).
- This is a hobby project. Read the script before you install it.

## How it works

1. Android runs on slot A. Slot B holds a U-Boot menu image (from HakiOS) with entries: Android / HakiOS / USB fastboot / exit.
2. About 40 s after Android finishes booting, the module checks: current slot is A, A is active and B is not (read from the GPT flags), the first B_BYTES of boot_b hash to the value you configured, and the bootctl binary hash. If all checks pass AND the file `/data/local/tmp/arm_on` exists, it calls `bootctl set-active-boot-slot 1`.
3. The next reboot starts slot B, which shows the menu. Choose Android and the phone returns to slot A, and the module arms again.
4. After arming it reads the GPT flags again. If B is not active, it reverts with `set-active-boot-slot 0`.
5. It never reboots the phone.

Every reboot from Android shows the menu. If you reboot before the 40 s delay, the menu is not armed yet and Android just starts again.

## Requirements

- Nothing Phone (1), unlocked bootloader, a working Android boot.
- APatch (or any root that runs module `boot-completed.sh` scripts in a context that can talk to the boot HAL). On my phone the APatch shell `su` could NOT talk to the HAL (context shell), but APatch module scripts could (context magisk). Magisk itself did not boot on my setup.
- `bootctl`, the HIDL boot@1.0 client from Magisk's files (https://github.com/topjohnwu/magisk_files, file `bootctl`), pushed to `/data/local/tmp/bootctl` and executable. Check its sha256 yourself.
- HakiOS menu image already flashed to boot_b following the HakiOS guide.
- A U-Boot menu image in slot B that returns to Android when you choose Android.

## Device-specific part: the wpss workaround (my phone only)

My phone has a hardware fault. Android bootlooped about 27 s after boot with `Fatal error on wpss! pcierc_link_start: Link Up Event Failed`, and the system restarted. The Wi-Fi chip (WCN6750) looks dead, and the wpss firmware matched stock byte for byte. To boot Android anyway I use a modified boot_a together with a stock vendor_boot_a. This is specific to my unit and its fault, so I do not publish the images or a step-by-step recipe here. If your phone is healthy, you do not need any of this. Skip it, and do not flash my images.

## Install steps (what I did)

1. Back up the GPT head and boot partitions, read only. Example from a PC with adb and root:
   ```
   adb shell "su -c 'dd if=/dev/block/sde bs=4096 count=8 2>/dev/null | base64'" | tr -d '\r' | base64 -d > gpt-head.bin
   ```
   (The disk may not be `sde` on your phone. `readlink -f /dev/block/by-name/boot_a` shows it.)
2. Get HakiOS and the menu into slot B following the HakiOS guide. Make sure choosing Android in the menu works.
3. Compute the hash of the part of boot_b you want to pin:
   ```
   adb shell "su -c 'dd if=/dev/block/by-name/boot_b bs=4096 count=<N> 2>/dev/null | sha256sum'"
   ```
   Use the same N for B_BYTES = N*4096.
4. Create `/data/local/tmp/arm.conf` from `module/arm.conf.example`:
   ```
   adb push arm.conf /data/local/tmp/arm.conf
   ```
5. Zip `module.prop` and `boot-completed.sh` (no folders), push the zip, install it with APatch (modules, install from storage), reboot.
6. After about a minute, `adb shell cat /data/local/tmp/arm.log`. You should see: `launched`, `pre a=.. b=..`, `checks ok`, `dry-run: no arm_on, not writing`. At this point nothing was written to the phone.
7. Only when you accept the write: `adb shell touch /data/local/tmp/arm_on`. Reboot. Android starts, and after 40 s the log should end with `armed ok`. Reboot again: the menu should appear.

## Rollback

- Stop arming: `adb shell touch /data/local/tmp/no_arm`, or remove the module.
- If the phone is stuck on the menu or loops: hold power for 10 s, then fastboot (Volume Down + power) and run `fastboot set_active a`, `fastboot reboot`.
- If the module breaks Android boot: APatch safe mode (Volume Down repeatedly during boot, not verified on every version), then remove the module.
- On my phone a boot loop on the way back to Android happened with USB plugged into a PC and stopped with the cable unplugged. I have not proven that the cable is the cause.

## Files

- `module/boot-completed.sh`: the script.
- `module/module.prop`: APatch module metadata.
- `module/arm.conf.example`: config template (your hashes).

## Notes and limits

- GPT geometry assumed: 4096-byte sectors, entries at LBA 2, 128 bytes each, attribute byte at entry offset 54 (bit 2 active, bit 6 successful, bit 7 unbootable). The script checks the GPT signature and skips if it does not match.
- The configurable script here was tested only on a simulated disk with a fake bootctl (dry run, arming, already armed, wrong boot_b hash, kill switch). An earlier version of the same logic, with my values hardcoded, ran on my phone. This version was not re-run on the phone.
- What works in iOS on my phone: iOS 16.5 boots to the home screen with touch. Wi-Fi and Bluetooth do not work in iOS (my Wi-Fi chip is dead anyway).

## Known issues

- Rendering glitch in iOS: white squares appear in Settings when opening the storage screen. This comes from the spacewar kernel port by xyz-sundram (https://github.com/xyz-sundram/hackios-xnu-kernel), not from this module or the dual boot setup.
- Wi-Fi and Bluetooth do not work in iOS. On my phone the Wi-Fi chip is also dead, so I could not test it either way.
- On my phone, returning from the menu to Android looped when USB was plugged into a PC. It stopped with the cable unplugged. The cable is not proven to be the cause.
- Tested on one phone only, so other issues on other units are possible.

## Credits

- HakiOS: https://github.com/oosexgang/hakios-xnu-kernel and its contributors.
- **Huge credits to xyz-sundram (u/Sundramm on Reddit: https://www.reddit.com/user/Sundramm/)** for the spacewar kernel port and bring-up guide that made iOS boot on this phone: https://github.com/xyz-sundram/hackios-xnu-kernel
- bootctl: Magisk files by topjohnwu.

## License

MIT, see [LICENSE](LICENSE). It covers only the script, config and README in this repo. HakiOS, the spacewar port and Magisk's bootctl keep their own licenses.
