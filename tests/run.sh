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
case "\$*" in *--list*) printf '0 > 2026-01-01_10-00-00 O Before update (pacman)\n1 > 2026-01-02_10-00-00 O Before update (pacman)\n2 > 2026-01-03_10-00-00 O Before update (pacman)\n3 > 2026-01-04_10-00-00 O Before update (pacman)\n';; esac
S
  for f in systemctl grub-mkconfig chroot blkid btrfs mount pkexec sudo btrfs-assistant-launcher; do printf '#!/bin/sh\necho "%s $*" >> %s\n' "$f" "$W/log" > "$W/bin/$f"; done   # never reach the real ones
  chmod +x "$W/bin/"*; }
run() { SUNSHINE_ROOT=$W/root SUNSHINE_FS=${FS:-ext4} SUNSHINE_UUID=abcd PATH=$W/bin:$PATH "$S" "$@" >"$W/out" 2>&1; }
conf() { cat "$W/root/etc/sunshine/snapshots.conf"; }

new; FS=btrfs run setup; check "btrfs -> snapper" grep -qx BACKEND=snapper "$W/root/etc/sunshine/snapshots.conf"
FS=btrfs run check; check "snapper check ok" [ $? = 0 ]
: > "$W/log"; FS=btrfs run hook pre; check "snapper pre made" grep -q 'create -t pre' "$W/log"; check "timeshift never used on snapper" bash -c "! grep -q timeshift $W/log"
: > "$W/log"; FS=btrfs run hook post; check "snapper post paired" grep -q 'pre-number 7' "$W/log"
mkdir -p "$W/root/usr/share/libalpm/hooks"; : > "$W/root/usr/share/libalpm/hooks/05-snap-pac-pre.hook"; : > "$W/log"; FS=btrfs run hook pre
check "with snap-pac no second snapshot" bash -c "! grep -q 'create -t pre' $W/log"

new; run setup; check "ext4 -> timeshift" grep -qx BACKEND=timeshift "$W/root/etc/sunshine/snapshots.conf"
check "snap-pac disabled on timeshift" grep -q 'snapshot = False' "$W/root/etc/snap-pac.ini"
: > "$W/log"; run hook pre; check "timeshift pre made" grep -q -- '--create' "$W/log"; check "snapper never used on timeshift" bash -c "! grep -q snapper $W/log"
check "keeps 3, prunes oldest" bash -c "grep -q -- '--delete --snapshot 2026-01-01_10-00-00' $W/log && ! grep -q -- '--delete --snapshot 2026-01-02' $W/log"
: > "$W/fail"; run hook pre; check "warn: failure does not stop pacman" [ $? = 0 ]; check "warn: says NOT made" grep -q 'NOT made' "$W/out"
sed -i 's/ON_FAILURE=warn/ON_FAILURE=abort/' "$W/root/etc/sunshine/snapshots.conf"; run hook pre; check "abort: failure stops pacman" [ $? = 1 ]
check "failure never claims success" bash -c "! grep -q 'Restore point created' $W/out"

new; run hook pre; check "unconfigured hook is silent" bash -c "[ ! -s $W/out ]"; check "unconfigured hook calls nothing" bash -c "[ ! -s $W/log ]"
run check; check "unconfigured check = 3" [ $? = 3 ]
printf 'BACKEND=snapper\n' > "$W/root/etc/sunshine/snapshots.conf"; run check; check "snapper on ext4 rejected" grep -q 'not btrfs' "$W/out"
: > "$W/log"; run create x; check "inconsistent backend refuses to create" [ $? = 3 ]; check "and runs nothing" bash -c "! grep -q create $W/log"
printf 'BACKEND=timeshift\n' > "$W/root/etc/sunshine/snapshots.conf"; mkdir -p "$W/root/etc/timeshift"; echo '{"btrfs_mode" : "false"}' > "$W/root/etc/timeshift/timeshift.json"; FS=btrfs run check; check "timeshift on btrfs rejected" grep -q 'uses Snapper' "$W/out"
new; FS=zfs run setup; check "zfs -> none" grep -qx BACKEND=none "$W/root/etc/sunshine/snapshots.conf"; : > "$W/log"; FS=zfs run hook pre; check "none: hook quiet" bash -c "[ ! -s $W/log ]"
new; FS=btrfs run setup; mkdir -p "$W/root/run/archiso"; : > "$W/log"; FS=btrfs run hook pre; check "live session: hook does nothing" bash -c "[ ! -s $W/log ]"
new; printf 'BACKEND=snapper\n' > "$W/root/etc/sunshine/snapshots.conf"; mkdir -p "$W/root/etc/snapper/configs"; : > "$W/root/etc/snapper/configs/root"; FS=btrfs run delete '1;rm -rf /'; check "delete rejects non-numbers" [ $? = 2 ]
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

echo "passed $pass, failed $fail"; [ $fail = 0 ]
