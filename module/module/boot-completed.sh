#!/system/bin/sh
# Arms slot B (the U-Boot menu) after each Android boot, with safety checks.
# Runs as an APatch/KernelSU module boot-completed script. Never reboots.
# Opt-in: nothing is written unless /data/local/tmp/arm_on exists.
# Kill switch: /data/local/tmp/no_arm
#
# Config file /data/local/tmp/arm.conf (shell syntax, key=value), REQUIRED:
#   B_SHA256=<sha256 of the first B_BYTES bytes of boot_b (the menu image)>
#   B_BYTES=<number of bytes to hash>
#   BOOTCTL_SHA256=<sha256 of the bootctl binary you use>   (optional check)
# Tested on one Nothing Phone (1) only.

L=${ARM_LOG:-/data/local/tmp/arm.log}
echo "== $(date) launched" >> $L
(
exec >> $L 2>&1
CONF=${ARM_CONF:-/data/local/tmp/arm.conf}
B=${ARM_BOOTCTL:-/data/local/tmp/bootctl}
BA=${ARM_BOOT_A:-/dev/block/by-name/boot_a}
BB=${ARM_BOOT_B:-/dev/block/by-name/boot_b}
FLAGDIR=${ARM_FLAGDIR:-/data/local/tmp}
[ -e $FLAGDIR/no_arm ] && { echo "skip: no_arm"; exit 0; }
[ -f $CONF ] || { echo "skip: no $CONF"; exit 0; }
. $CONF
[ -n "$B_SHA256" ] && [ -n "$B_BYTES" ] || { echo "skip: B_SHA256/B_BYTES missing in conf"; exit 0; }

# GPT geometry (4096-byte sectors, entries at LBA 2, 128 B each).
# Attribute flags: byte 54 of the entry. bit2 = active, bit6 = successful, bit7 = unbootable.
nA=$(readlink -f $BA | sed 's/.*[^0-9]//')
nB=$(readlink -f $BB | sed 's/.*[^0-9]//')
D=$(readlink -f $BA | sed 's/[0-9]*$//')
[ -n "$nA" ] && [ -n "$nB" ] && [ -n "$D" ] || { echo "skip: cannot resolve boot_a/boot_b"; exit 0; }
offA=$((8192 + (nA - 1) * 128 + 54))
offB=$((8192 + (nB - 1) * 128 + 54))
sig=$(dd if=$D bs=1 skip=4096 count=8 2>/dev/null)
[ "$sig" = "EFI PART" ] || { echo "skip: no GPT signature at LBA1 (sector size?)"; exit 0; }
flag() { dd if=$D bs=1 skip=$1 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n'; }
state() { fa=$(flag $offA); fb=$(flag $offB); echo "$1 a=$fa b=$fb"; }

sleep ${ARM_DELAY:-40}
if [ -n "$BOOTCTL_SHA256" ]; then
  h=$(sha256sum $B | cut -d' ' -f1)
  [ "$h" = "$BOOTCTL_SHA256" ] || { echo "skip: bootctl hash $h"; exit 0; }
fi
cur=$($B get-current-slot)
[ "$cur" = "0" ] || { echo "skip: current slot $cur"; exit 0; }
state pre
[ $((0x$fa & 4)) -ne 0 ] && [ $((0x$fb & 4)) -eq 0 ] || { echo "skip: not a-active/b-inactive"; exit 0; }
hb=$(dd if=$BB bs=4096 count=$(( (B_BYTES + 4095) / 4096 )) 2>/dev/null | head -c $B_BYTES | sha256sum | cut -d' ' -f1)
[ "$hb" = "$B_SHA256" ] || { echo "skip: boot_b hash $hb"; exit 0; }
echo "checks ok"
[ -e $FLAGDIR/arm_on ] || { echo "dry-run: no arm_on, not writing"; exit 0; }
echo "arming b"; $B set-active-boot-slot 1; echo "rc=$?"
sleep ${ARM_DELAY2:-3}
state post
if [ $((0x$fb & 4)) -ne 0 ] && [ $((0x$fa & 4)) -eq 0 ]; then echo "armed ok"
else echo "verify failed, reverting"; $B set-active-boot-slot 0; echo "rc=$?"; sleep 3; state revert; fi
) &
exit 0
