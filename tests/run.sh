#!/usr/bin/env bash
# Behaviour tests with a fake root and fake snapper/timeshift; needs no root and touches nothing outside a temp dir.
cd "$(dirname "$0")/.."; S=$PWD/bin/sunshine-snapshot; pass=0; fail=0
ok() { pass=$((pass+1)); }; no() { fail=$((fail+1)); echo "FAIL: $1"; }
check() { local name=$1; shift; if "$@"; then ok; else no "$name"; fi; }
new() { W=$(mktemp -d); mkdir -p "$W/bin" "$W/root/etc/sunshine" "$W/root/usr/bin"; : > "$W/log"
  cat > "$W/bin/snapper" <<S
#!/bin/sh
echo "snapper \$*" >> $W/log
[ -f $W/fail ] && exit 1
case "\$*" in *create-config*) mkdir -p $W/root/etc/snapper/configs; : > $W/root/etc/snapper/configs/root;; *" -p "*) echo 7;; esac
S
  cat > "$W/bin/timeshift" <<S
#!/bin/sh
echo "timeshift \$*" >> $W/log
[ -f $W/fail ] && exit 1
[ -f $W/nosnap ] && case "\$*" in *--list*) exit 1;; esac
case "\$*" in *--list*) printf '0 > 2026-01-01_10-00-00 O Before update (pacman)\n1 > 2026-01-02_10-00-00 O Before update (pacman)\n2 > 2026-01-03_10-00-00 O Before update (pacman)\n3 > 2026-01-04_10-00-00 O Before update (pacman)\n';; esac
S
  for f in systemctl grub-mkconfig chroot blkid btrfs mount pkexec sudo btrfs-assistant-launcher; do printf '#!/bin/sh\necho "%s $*" >> %s\n' "$f" "$W/log" > "$W/bin/$f"; done   # never reach the real ones
  chmod +x "$W/bin/"*; }
run() { SUNSHINE_ROOT=$W/root SUNSHINE_FS=${FS:-ext4} SUNSHINE_UUID=abcd PATH=$W/bin:$PATH "$S" "$@" >"$W/out" 2>&1; }
conf() { cat "$W/root/etc/sunshine/snapshots.conf"; }

new; FS=btrfs run setup; check "btrfs -> snapper" grep -qx BACKEND=snapper "$W/root/etc/sunshine/snapshots.conf"
FS=btrfs run check; check "snapper check ok" [ $? = 0 ]
: > "$W/log"; FS=btrfs run hook pre; check "snapper pre made" grep -q 'create -t pre' "$W/log"; check "timeshift never used on snapper" bash -c "! grep -q '^timeshift ' $W/log"
: > "$W/log"; FS=btrfs run hook post; check "snapper post paired" grep -q 'pre-number 7' "$W/log"
mkdir -p "$W/root/usr/share/libalpm/hooks"; : > "$W/root/usr/share/libalpm/hooks/05-snap-pac-pre.hook"; : > "$W/log"; FS=btrfs run hook pre
check "with snap-pac no second snapshot" bash -c "! grep -q 'create -t pre' $W/log"

new; run setup; check "ext4 -> timeshift" grep -qx BACKEND=timeshift "$W/root/etc/sunshine/snapshots.conf"
check "snap-pac disabled on timeshift" grep -q 'snapshot = False' "$W/root/etc/snap-pac.ini"
: > "$W/log"; run hook pre; check "timeshift pre made" grep -q -- '--create' "$W/log"; check "snapper never used on timeshift" bash -c "! grep -q '^snapper ' $W/log"
check "keeps 3, prunes oldest" bash -c "grep -q -- '--delete --snapshot 2026-01-01_10-00-00' $W/log && ! grep -q -- '--delete --snapshot 2026-01-02' $W/log"
mkdir -p "$W/root/timeshift/snapshots/2026-01-01_10-00-00"; : > "$W/fail"; run hook pre; check "warn: failure does not stop pacman" [ $? = 0 ]; check "warn: says NOT made" grep -q 'NOT made' "$W/out"
sed -i 's/ON_FAILURE=warn/ON_FAILURE=abort/' "$W/root/etc/sunshine/snapshots.conf"; run hook pre; check "abort: failure stops pacman" [ $? = 1 ]
check "failure never claims success" bash -c "! grep -q 'Restore point created' $W/out"

# research/330 B4: the first restore point on ext4 is a full copy: not while pacman waits
new; run setup; : > "$W/nosnap"; : > "$W/log"; run hook pre
check "first copy not made at update time" bash -c "! grep -q -- '--create' $W/log"; check "says why" grep -q 'daily point' "$W/out"; check "update goes on" [ $? = 0 ]
: > "$W/log"; SUNSHINE_FULL_COPY=yes run hook pre; check "full copy on request" grep -q -- '--create' "$W/log"
: > "$W/log"; SUNSHINE_COPY_USED=900 SUNSHINE_COPY_AVAIL=1000 run timeline; check "timeline refuses a copy over a third of the free space" bash -c "! grep -q -- '--create' $W/log"
: > "$W/log"; SUNSHINE_COPY_USED=100 SUNSHINE_COPY_AVAIL=1000 run timeline; check "timeline makes a copy that fits" grep -q -- '--create' "$W/log"

new; run hook pre; check "unconfigured hook is silent" bash -c "[ ! -s $W/out ]"; check "unconfigured hook calls nothing" bash -c "[ ! -s $W/log ]"
run check; check "unconfigured check = 3" [ $? = 3 ]
printf 'BACKEND=snapper\n' > "$W/root/etc/sunshine/snapshots.conf"; run check; check "snapper on ext4 rejected" grep -q 'not btrfs' "$W/out"
: > "$W/log"; run create x; check "inconsistent backend refuses to create" [ $? = 3 ]; check "and runs nothing" bash -c "! grep -q create $W/log"
printf 'BACKEND=timeshift\n' > "$W/root/etc/sunshine/snapshots.conf"; mkdir -p "$W/root/etc/timeshift"; echo '{"btrfs_mode" : "false"}' > "$W/root/etc/timeshift/timeshift.json"; FS=btrfs run check; check "timeshift on btrfs rejected" grep -q 'uses Snapper' "$W/out"
new; FS=zfs run setup; check "zfs -> none" grep -qx BACKEND=none "$W/root/etc/sunshine/snapshots.conf"; : > "$W/log"; FS=zfs run hook pre; check "none: hook quiet" bash -c "[ ! -s $W/log ]"
new; FS=btrfs run setup; mkdir -p "$W/root/run/archiso"; : > "$W/log"; FS=btrfs run hook pre; check "live session: hook does nothing" bash -c "[ ! -s $W/log ]"
new; printf 'BACKEND=snapper\n' > "$W/root/etc/sunshine/snapshots.conf"; mkdir -p "$W/root/etc/snapper/configs"; : > "$W/root/etc/snapper/configs/root"; FS=btrfs run delete '1;rm -rf /'; check "delete rejects non-numbers" [ $? = 2 ]
# config values allow inline comments outside quotes and trailing whitespace
new; printf 'BACKEND=none\n' > "$W/root/etc/sunshine/snapshots.conf"; run backend; check "plain config value" grep -qx none "$W/out"
printf 'BACKEND=none   # configured off\n' > "$W/root/etc/sunshine/snapshots.conf"; run backend; check "inline config comment" grep -qx none "$W/out"
printf 'BACKEND="none #inside"\n' > "$W/root/etc/sunshine/snapshots.conf"; run backend; check "hash inside quotes is kept" grep -qx 'none#inside' "$W/out"
printf 'BACKEND=none \t\n' > "$W/root/etc/sunshine/snapshots.conf"; run backend; check "trailing whitespace is removed" grep -qx none "$W/out"
printf '# comment only\n\n' > "$W/root/etc/sunshine/snapshots.conf"; run backend; check "comment-only line ignored" grep -qx unconfigured "$W/out"
new; run backend; check "missing config file is unconfigured" grep -qx unconfigured "$W/out"
# a saved choice from another file system is corrected before it can act (the two reported bugs)
new; printf 'BACKEND=snapper\nPRE_UPDATE=yes\n' > "$W/root/etc/sunshine/snapshots.conf"; : > "$W/log"; FS=ext4 run hook pre
check "ext4 with snapper saved: switches to timeshift" grep -qx BACKEND=timeshift "$W/root/etc/sunshine/snapshots.conf"
check "ext4: snapper never makes a snapshot" bash -c "! grep -q 'snapper.*create' $W/log"
check "ext4: timeshift makes it" grep -q -- 'timeshift.*--create' "$W/log"
check "ext4: snapper timers switched off" grep -q 'systemctl disable --now snapper-timeline.timer' "$W/log"
check "ext4: snap-pac told to stay quiet" grep -q 'snapshot = False' "$W/root/etc/snap-pac.ini"
new; printf 'BACKEND=timeshift\nPRE_UPDATE=yes\n' > "$W/root/etc/sunshine/snapshots.conf"; : > "$W/log"; FS=btrfs run hook pre
check "btrfs with timeshift saved: switches to snapper" grep -qx BACKEND=snapper "$W/root/etc/sunshine/snapshots.conf"
check "btrfs: timeshift makes nothing" bash -c "! grep -q -- 'timeshift.*--create' $W/log"
check "btrfs: timeshift timer switched off" grep -q 'systemctl disable --now sunshine-timeshift.timer' "$W/log"
new; printf 'BACKEND=none\n' > "$W/root/etc/sunshine/snapshots.conf"; : > "$W/log"; FS=ext4 run reconcile
check "switched off by the person stays off" bash -c "grep -qx BACKEND=none $W/root/etc/sunshine/snapshots.conf && [ ! -s $W/log ]"
new; printf 'BACKEND=snapper\n' > "$W/root/etc/sunshine/snapshots.conf"; mkdir -p "$W/root/run/archiso"; : > "$W/log"; FS=ext4 run reconcile
check "live session: nothing is reconfigured" bash -c "[ ! -s $W/log ]"

C() { printf '%s/root/etc/sunshine/snapshots.conf' "$W"; }
saved() { printf 'BACKEND=%s\nPRE_UPDATE=yes\n' "$1" > "$(C)"; }
# a snapshot booted from GRUB, a container, or an unknown root: never reconfigured
for t in overlay tmpfs squashfs; do new; saved snapper; : > "$W/log"; FS=$t run reconcile; check "$t root: left alone" bash -c "grep -qx BACKEND=snapper $(C) && [ ! -s $W/log ]"; done
# neither tool usable: off, remembered as setup's choice, retried when the tool arrives
new; saved snapper; mv "$W/bin/timeshift" "$W/ts.later"
if command -v timeshift >/dev/null; then echo "skip: neither-installed cases (the host has timeshift)"; else
FS=ext4 run reconcile; check "tool missing: off" grep -qx BACKEND=none "$(C)"; check "tool missing: reason kept" grep -qx OFF_REASON=setup "$(C)"
: > "$W/log"; FS=ext4 run hook pre; check "tool still missing: hook does not stop pacman" [ $? = 0 ]
mv "$W/ts.later" "$W/bin/timeshift"; FS=ext4 run hook pre
check "tool installed later: picked up" grep -qx BACKEND=timeshift "$(C)"; check "reason removed" bash -c "! grep -q OFF_REASON $(C)"
fi
new; saved none; FS=btrfs run hook pre; check "a person's none survives the hook" grep -qx BACKEND=none "$(C)"
# btrfs -> ext4: Timeshift settings from the old file system
J() { printf '%s/root/etc/timeshift/timeshift.json' "$W"; }
new; saved snapper; mkdir -p "$W/root/etc/timeshift"; echo '{"backup_device_uuid" : "old", "btrfs_mode" : "true"}' > "$(J)"; FS=ext4 run reconcile
check "btrfs-mode json replaced" grep -q '"btrfs_mode" : "false"' "$(J)"; check "old json kept" grep -q '"true"' "$(J).sunshine-bak"
FS=ext4 run check; check "usable after replacing" [ $? = 0 ]
new; saved snapper; mkdir -p "$W/root/etc/timeshift"; echo '{"backup_device_uuid" : "gone", "btrfs_mode" : "false"}' > "$(J)"
printf '#!/bin/sh\nexit 2\n' > "$W/bin/blkid"; FS=ext4 run reconcile; check "vanished backup device replaced" grep -q '"abcd"' "$(J)"
new; saved snapper; mkdir -p "$W/root/etc/timeshift"; echo '{"backup_device_uuid" : "usb-disk", "btrfs_mode" : "false"}' > "$(J)"; FS=ext4 run reconcile
check "existing backup disk kept" grep -q usb-disk "$(J)"
new; mkdir -p "$W/root/etc/timeshift"; echo '{"backup_device_uuid" : "gone", "btrfs_mode" : "false"}' > "$(J)"; printf '#!/bin/sh\nexit 2\n' > "$W/bin/blkid"; FS=ext4 run setup
check "plain setup keeps an unplugged backup disk" grep -q gone "$(J)"
# timeshift -> btrfs with a snapper config that has no .snapshots subvolume
new; saved timeshift; mkdir -p "$W/root/etc/snapper/configs" "$W/root/etc/conf.d"; echo stale > "$W/root/etc/snapper/configs/root"; echo 'SNAPPER_CONFIGS="home root"' > "$W/root/etc/conf.d/snapper"
printf '#!/bin/sh\nexit 1\n' > "$W/bin/btrfs"; FS=btrfs run reconcile
check "stale snapper config set aside" grep -qx stale "$W/root/etc/snapper/root.sunshine-bak"; check "and made again" grep -q create-config "$W/log"
check "other snapper config stays registered" grep -qx 'SNAPPER_CONFIGS="home"' "$W/root/etc/conf.d/snapper"
# ext4 root with the person's own Snapper volume: its timers and snap-pac settings stay
new; saved snapper; mkdir -p "$W/root/etc/snapper/configs"; : > "$W/root/etc/snapper/configs/data"
printf '[root]\nsnapshot = True\n[data]\nsnapshot = True\n' > "$W/root/etc/snap-pac.ini"; FS=ext4 run reconcile
check "other volume: snapper timers kept" bash -c "! grep -qE 'disable.*snapper-(timeline|cleanup)' $W/log"
check "other volume: grub-btrfsd still off" grep -q 'disable --now grub-btrfsd' "$W/log"
check "other volume: snap-pac section kept" grep -q '^\[data\]' "$W/root/etc/snap-pac.ini"
check "root section replaced once" [ "$(grep -c '^\[root\]' "$W/root/etc/snap-pac.ini")" = 1 ]
FS=ext4 run reconcile; check "twice: original still saved" grep -q 'snapshot = True' "$W/root/etc/snap-pac.ini.sunshine-orig"
FS=btrfs run setup; check "back on snapper: own snap-pac.ini restored" bash -c "printf '[root]\nsnapshot = True\n[data]\nsnapshot = True\n' | cmp -s - $W/root/etc/snap-pac.ini"
# an old timeshift-autosnap hook on btrfs, with the saved choice already right
H() { printf '%s/root/etc/pacman.d/hooks/00-timeshift-autosnap.hook' "$W"; }
autosnap() { mkdir -p "$W/root/usr/share/libalpm/hooks"; printf '[Action]\nExec = /usr/bin/timeshift-autosnap\n' > "$W/root/usr/share/libalpm/hooks/00-timeshift-autosnap.hook"; }
new; FS=btrfs run setup; autosnap; : > "$W/log"; FS=btrfs run reconcile
check "autosnap hook masked on btrfs" [ "$(readlink "$(H)")" = /dev/null ]
check "leftover timeshift timer off" grep -q 'disable --now sunshine-timeshift.timer' "$W/log"
check "snapper timers untouched" bash -c "! grep -qE 'disable.*snapper-' $W/log"
FS=btrfs run reconcile; check "masking twice is harmless" [ "$(wc -l < "$W/root/etc/sunshine/masked-hooks")" = 1 ]
FS=ext4 run reconcile; check "unmasked when moved to ext4" [ ! -L "$(H)" ]
new; autosnap; mkdir -p "$W/root/etc/pacman.d/hooks"; echo mine > "$(H)"; FS=btrfs run setup; check "own override left alone" grep -qx mine "$(H)"
new; autosnap; mkdir -p "$W/root/etc/pacman.d/hooks"; ln -s /dev/null "$(H)"; FS=ext4 run setup; check "a person's own mask stays" [ -L "$(H)" ]
new; saved none; autosnap; : > "$W/log"; FS=btrfs run reconcile; check "off: nothing tidied" bash -c "[ ! -s $W/log ] && [ ! -e $(H) ]"
# without root nothing is half-written
new; saved snapper; SUNSHINE_ROOT= SUNSHINE_EUID=1000 SUNSHINE_FS=ext4 PATH=$W/bin:$PATH "$S" setup "$W/root" >"$W/out" 2>&1; check "setup without root refuses" bash -c "grep -q 'needs root' $W/out && grep -qx BACKEND=snapper $(C)"
# a number left by an interrupted transaction is not reused
new; FS=btrfs run setup; mkdir -p "$W/root/run/sunshine"; echo 3 > "$W/root/run/sunshine/snapper-pre"; : > "$W/fail"; FS=btrfs run hook pre; check "stale pre number dropped" [ ! -e "$W/root/run/sunshine/snapper-pre" ]

# Garuda's limits: set at setup, found and corrected later, and a system that follows them is left alone
new; FS=btrfs run setup; check "setup sets Garuda's limits" bash -c "grep -q 'set-config.*NUMBER_LIMIT=10' $W/log && grep -q 'TIMELINE_CREATE=no' $W/log"
printf 'NUMBER_LIMIT="8"\nTIMELINE_CREATE="yes"\n' > "$W/root/etc/snapper/configs/root"
FS=btrfs run tune --check; check "tune --check reports a difference" [ $? = 1 ]
: > "$W/log"; FS=btrfs run tune; check "tune changes it" grep -q 'set-config.*NUMBER_LIMIT=10' "$W/log"
snapper_conf() { mkdir -p "$W/root/etc/snapper/config-templates"; printf 'NUMBER_LIMIT="7"\n' > "$W/root/etc/snapper/config-templates/garuda"; }
snapper_conf; : > "$W/log"; FS=btrfs run tune; check "the Garuda template wins over the built-in numbers" grep -q 'NUMBER_LIMIT=7' "$W/log"
( cd "$W/root/etc/snapper" && rm -rf config-templates; ); FS=btrfs run tune >/dev/null 2>&1
policy=$(SUNSHINE_ROOT="$W/root" bash -c ". <(sed -n '/^snapper_policy() {/,/^}/p' $S); R=\$SUNSHINE_ROOT; snapper_policy" 2>/dev/null | tr '\n' ' ')
printf '%s' "$policy" | tr ' ' '\n' | sed 's/^\(.*\)=\(.*\)$/\1="\2"/' > "$W/root/etc/snapper/configs/root"
FS=btrfs run tune --check >/dev/null; check "a system that follows the limits is left alone" [ $? = 0 ]

# one restore point per update run (research/300 B6): the update marks its session, later transactions of the same run add none
new; run setup; : > "$W/log"; SUNSHINE_ONE_RESTORE_POINT=1 run hook pre; check "session: first transaction makes the point" grep -q -- '--create' "$W/log"
: > "$W/log"; SUNSHINE_ONE_RESTORE_POINT=1 run hook pre; check "session: the next transactions make none" bash -c "! grep -q -- '--create' $W/log"
rm -f "$W/root/run/sunshine/restore-point-session"; : > "$W/log"; run hook pre; check "no session: every transaction still makes its point" grep -q -- '--create' "$W/log"
: > "$W/log"; run hook pre; check "no session variable: never skipped" grep -q -- '--create' "$W/log"

echo "passed $pass, failed $fail"; bash tests/rollback.sh && [ $fail = 0 ]
