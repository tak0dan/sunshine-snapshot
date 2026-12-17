#!/usr/bin/env bash
# `rollback` and the snapshot login notice against a fake btrfs top level made of plain directories: a directory with a .subvol file is a
# subvolume. No root, nothing outside temporary directories. Failures are injected with: inject TOOL "text in its arguments" [kill-signal]
cd "$(dirname "$0")/.."; S=$PWD/bin/sunshine-snapshot; N=$PWD/bin/sunshine-snapshot-notice; pass=0; fail=0
ok() { pass=$((pass+1)); }; no() { fail=$((fail+1)); echo "FAIL: $1"; [ -z "${V:-}" ] || cat "$W/out"; }
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok; else no "$name"; fi; }
ALL=()
sub() { mkdir -p "$1" && : > "$1/.subvol"; }
stub() { { printf '#!/usr/bin/env bash\nW=%q\n' "$W"; cat <<'S'
name=${0##*/}
printf '%s %s\n' "$name" "$*" >> "$W/log"
sig=
if [ -f "$W/inject" ]; then
  while IFS='|' read -r tool text s; do
    [ "$tool" = "$name" ] && [[ "$*" == *"$text"* ]] || continue
    [ -n "$s" ] || { echo "$name: injected failure" >&2; exit 1; }
    sig=$s
  done < "$W/inject"
fi
S
  cat; } > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
new() {
  W=$(mktemp -d) || exit 1; ALL+=("$W"); R=$W/root; T=$W/top; : > "$W/log"
  mkdir -p "$W/bin" "$R/etc/sunshine" "$R/proc" "$R/run" "$T"
  echo BACKEND=snapper > "$R/etc/sunshine/snapshots.conf"
  sub "$T/@"; mkdir -p "$T/@/etc" "$T/@/usr" "$T/@/var/lib/pacman"; echo broken > "$T/@/etc/state"; echo 'UUID=x / btrfs subvol=/@ 0 0' > "$T/@/etc/fstab"
  sub "$T/@/.snapshots"; mkdir -p "$T/@/.snapshots/5"; echo '<snapshot><description>Before update</description></snapshot>' > "$T/@/.snapshots/5/info.xml"
  sub "$T/@/.snapshots/5/snapshot"; local s=$T/@/.snapshots/5/snapshot
  mkdir -p "$s/etc" "$s/usr" "$s/.snapshots" "$s/var/lib/pacman" "$s/var/lib/machines"; echo good > "$s/etc/state"; cp "$T/@/etc/fstab" "$s/etc/fstab"; : > "$s/var/lib/pacman/db.lck"
  mkdir -p "$s/usr/lib/systemd" "$s/boot" "$R/sys/firmware/efi"
  echo x > "$s/usr/lib/systemd/systemd"; echo x > "$s/boot/vmlinuz-linux"; echo x > "$s/boot/initramfs-linux.img"
  sub "$T/@/var/lib/machines"; echo data > "$T/@/var/lib/machines/disk"
  echo 'BOOT_IMAGE=/@/boot/vmlinuz-linux root=/dev/mapper/sunroot rw rootflags=subvol=@ quiet' > "$R/proc/cmdline"
  stub sudo <<'S'
exit 1
S
  stub pkexec <<'S'
exit 1
S
  stub su <<'S'
exit 1
S
  stub findmnt <<'S'
case "$*" in *FSTYPE*boot/efi*) cat "$W/espfs" 2>/dev/null || echo vfat;; *FSROOT*) cat "$W/fsroot" 2>/dev/null || echo /@;;
  *FSTYPE*) cat "$W/fstype" 2>/dev/null || echo btrfs;; *SOURCE*) echo '/dev/mapper/sunroot[/@]';; esac
S
  stub blkid <<'S'
if grep -qx ext4 "$W/fstype" 2>/dev/null; then echo ext4; else echo btrfs; fi
S
  stub findfs <<'S'
echo /dev/fake2
S
  stub mount <<'S'
dst=${!#}; rmdir "$dst" && ln -s "$W/top" "$dst"
S
  stub umount <<'S'
dst=${!#}; [ -L "$dst" ] && rm "$dst" && mkdir "$dst"
S
  stub btrfs <<'S'
case "$1 $2" in
  "subvolume show") [ -f "$3/.subvol" ] ;;
  "subvolume snapshot") cp -a "$3" "$4" ;;
  "subvolume list") deep=; [ ! -f "$W/deep" ] || deep=1; base=$(realpath "$4"); top=$(realpath "$W/top")
    find "$base" -mindepth 2 -name .subvol -printf '%h\n' | sort | while read -r d; do
      p=${d%/*}; while [ "$p" != "$base" ] && [ ! -f "$p/.subvol" ]; do p=${p%/*}; done
      [ "$p" != "$base" ] && [ -z "$deep" ] || echo "ID 1 gen 1 top level 5 path ${d#"$top"/}"
    done ;;
  *) exit 9 ;;
esac
S
  stub mv <<'S'
/usr/bin/mv "$@"; rc=$?
[ -z "$sig" ] || kill "-$sig" "$PPID"
exit $rc
S
  stub rmdir <<'S'
/usr/bin/rmdir "$@"
S
  stub sync <<'S'
S
  stub pidof <<'S'
[ -f "$W/pacman-runs" ]
S
  stub systemctl <<'S'
S
  stub grub-editenv <<'S'
case $2 in list) cat "$1" ;; set) shift 2; printf '%s\n' "$@" > "$W/env.new"; cat "$W/env.new" > "${W}/root/boot/efi/sunshine/bootstate"
  [ -z "$sig" ] || kill "-$sig" "$PPID" ;; esac
S
  stub notify-send <<'S'
[ ! -f "$W/no-daemon" ]
S
  stub grub-install <<'S'
S
  stub lsblk <<'S'
cat "$W/lsblk" 2>/dev/null || printf '%s\n' '/dev/mapper/sunroot crypt' '/dev/sda2 part' '/dev/sda disk'
S
}
inject() { echo "$1|$2|${3:-}" >> "$W/inject"; }
# rollback ARGS..., answering the questions from $ANSWER
rb() { printf '%b' "${ANSWER-yes\nn\n}" | SUNSHINE_ROOT=$R PATH=$W/bin:$PATH "$S" rollback "$@" >"$W/out" 2>&1; rc=$?; }
tree() { ( cd "$T/@" && find . -printf '%p %y\n' | sort && cat etc/state .snapshots/5/snapshot/etc/state var/lib/machines/disk ); }
untouched() { [ "$rc" != 0 ] && [ "$(tree)" = "$before" ]; }
backup() { echo "$T"/@_backup_*; }
booted() { echo "BOOT_IMAGE=/x root=$1 rw rootflags=$2 quiet" > "$R/proc/cmdline"; }
restored() {
  [ "$rc" = 0 ] && grep -qx good "$T/@/etc/state" && grep -qx broken "$(backup)/etc/state" && grep -qx data "$T/@/var/lib/machines/disk" &&
  [ -f "$T/@/.snapshots/.subvol" ] && grep -q good "$T/@/.snapshots/5/snapshot/etc/state" && [ ! -e "$T/@/var/lib/pacman/db.lck" ] &&
  [ ! -e "$(backup)/.snapshots" ] && [ ! -e "$(backup)/var/lib/pacman/db.lck" ] && ! ls -d "$T"/@_restore_* 2>/dev/null
}

new; rb 5; check "rollback 5 restores, keeps the old system, carries child subvolumes" restored
check "exchange is atomic and never copies" grep -q 'mv --exchange --no-copy -T' "$W/log"
check "the mount is released" bash -c "! ls -d $R/run/sunshine-rollback.*/ 2>/dev/null"
new; booted /dev/mapper/sunroot 'noatime,subvol=@/.snapshots/5/snapshot'; echo overlay > "$W/fstype"; rb
check "booted in a snapshot on an overlay, root=/dev/mapper, no ID" restored
new; booted UUID=abc 'subvol="/@/.snapshots/5/snapshot"'; echo overlay > "$W/fstype"; rb
check "root=UUID= is resolved with findfs, quotes and leading slash accepted" restored
check "findfs was asked" grep -qx 'findfs UUID=abc' "$W/log"

new; : > "$W/deep"; rb 5; check "nested subvolumes listed too: they travel with their parent" restored

refuses() { # name text args...
  local name=$1 text=$2; shift 2; before=$(tree); rb "$@"; check "$name: refused, nothing changed" untouched; check "$name: says why" grep -qi -- "$text" "$W/out"; }
new; refuses "normal boot without ID" "not started from a snapshot"
new; refuses "unknown ID" "no restore point 9" 9
new; refuses "not a number" "not a snapshot number" '5/../..'
new; echo BACKEND=timeshift > "$R/etc/sunshine/snapshots.conf"; refuses "timeshift backend" "snapper" 5
new; mkdir -p "$R/run/archiso"; refuses "live medium" "live" 5
new; before=$(tree); printf 'yes\n' | SUNSHINE_EUID=1000 SUNSHINE_ROOT=$R PATH=$W/bin:$PATH "$S" rollback 5 >"$W/out" 2>&1; rc=$?; check "not root" untouched
new; ANSWER='n\n' refuses "answered no" "nothing was changed" 5
new; ANSWER='' refuses "no answer (closed input)" "nothing was changed" 5
new; echo ext4 > "$W/fstype"; refuses "not btrfs" "btrfs" 5
new; : > "$W/pacman-runs"; refuses "pacman is running" "pacman" 5
new; rm "$T/@/.subvol"; rb 5; check "@ is not a subvolume: refused" [ "$rc" != 0 ]
new; rm "$T/@/.snapshots/.subvol"; refuses ".snapshots is a plain directory" "subvolume" 5
new; echo 'UUID=x / btrfs subvolid=256 0 0' > "$T/@/.snapshots/5/snapshot/etc/fstab"; refuses "fstab mounts / by number" "subvolid" 5
new; echo 'UUID=y /boot ext4 defaults 0 0' >> "$T/@/.snapshots/5/snapshot/etc/fstab"; refuses "separate /boot" "/boot" 5
new; echo keep > "$T/@/.snapshots/5/snapshot/var/lib/machines/own"; refuses "non-empty directory in the way" "not empty" 5
check "that directory is still there" grep -qx keep "$T/@/.snapshots/5/snapshot/var/lib/machines/own"
new; rm -r "$T/@/.snapshots/5/snapshot/var/lib"; mkdir "$W/outside"; ln -s "$W/outside" "$T/@/.snapshots/5/snapshot/var/lib"; refuses "symlink leading out of the copy" "outside" 5
check "nothing went through the symlink" bash -c "[ -z \"\$(ls -A $W/outside)\" ]"

# every step fails once: @ must be exactly as before
for f in 'mount|subvolid' 'btrfs|subvolume show' 'btrfs|subvolume snapshot' 'btrfs|subvolume list' 'rmdir|/var/lib/machines' 'rmdir|/.snapshots' \
         'mv|/.snapshots' 'mv|/var/lib/machines' 'mv|--exchange'; do
  new; before=$(tree)
  if [[ $f == mv* ]]; then stub mv <<'S'
[ ! -f "$W/once" ] && [[ "$*" == *"$(cat "$W/fault")"* ]] && { : > "$W/once"; exit 1; }
exec /usr/bin/mv "$@"
S
    echo "${f#*|}" > "$W/fault"; else inject "${f%|*}" "${f#*|}"; fi
  rb 5; check "failure at $f leaves @ as before" untouched
  check "failure at $f reports it" grep -qi 'nothing was restored' "$W/out"
done
for sig in INT TERM HUP; do
  new; before=$(tree); inject mv '/.snapshots' "$sig"
  stub mv <<'S'
/usr/bin/mv "$@"; rc=$?
[ -z "$sig" ] || [ -f "$W/once" ] || { : > "$W/once"; kill "-$sig" "$PPID"; }
exit $rc
S
  rb 5; check "$sig in the middle of the moves: put back" untouched
done
# power loss or kill -9 in the middle: the next run puts the subvolumes back first
for at in '/.snapshots' '/var/lib/machines'; do
  new; before=$(tree); inject mv "$at" KILL; rb 5; rm "$W/inject"; check "killed after moving $at" [ "$rc" != 0 ]
  ANSWER='n\n' rb 5; check "next run after kill at $at repairs @" [ "$(tree)" = "$before" ]
  rb 5; check "and then restores after kill at $at" bash -c "grep -qx good $T/@/etc/state && grep -qx data $T/@/var/lib/machines/disk && [ -f $T/@/.snapshots/.subvol ]"
done
new; inject mv '--exchange' KILL; rb 5; rm "$W/inject"; rb 5
check "killed right after the exchange: the restored system is intact" bash -c "grep -qx good $T/@/etc/state && grep -qx data $T/@/var/lib/machines/disk && [ -f $T/@/.snapshots/.subvol ] && grep -rqx broken $T/@_restore_*/etc/state"
new; inject mv '@_backup_' ; rb 5; check "final rename fails: restored, old system under @_restore_" bash -c "[ $rc = 0 ] && grep -qx good $T/@/etc/state && grep -qx broken $T/@_restore_*/etc/state && grep -q '@_restore_' $W/out"
new; inject sync ''; rb 5; check "sync fails after the exchange: still reported as restored" [ "$rc" = 0 ]
new; inject umount ''; rb 5; check "umount fails: nothing under the mount is removed" bash -c "grep -qx good $T/@/etc/state && grep -qx broken $T/@_backup_*/etc/state"

# boot guard: a pending update try must not swap @ again
guard() { mkdir -p "$R/boot/efi/sunshine" "$R/etc/grub.d"; echo "sun_state=$1" > "$R/boot/efi/sunshine/bootstate"; : > "$R/etc/grub.d/15_sunshine_bootguard"; chmod +x "$R/etc/grub.d/15_sunshine_bootguard"; }
for st in armed try2 rollback; do new; guard "$st"; rb 5; check "boot guard $st is disarmed" grep -qx sun_state=good "$R/boot/efi/sunshine/bootstate"; done
new; guard try1; inject mv --exchange; before=$(tree); rb 5; check "exchange fails: boot guard state kept" grep -qx sun_state=try1 "$R/boot/efi/sunshine/bootstate"
new; guard armed; inject grub-editenv ' set '; refuses "boot guard cannot be disarmed" "boot guard" 5
new; guard swapping; refuses "boot guard is swapping" "sunshine-bootguard confirm" 5
new; guard armed; rm "$R/boot/efi/sunshine/bootstate"; refuses "boot guard on, EFI partition not mounted" "/boot/efi" 5

new; rb 5; check "asks to restart, no by default" bash -c "! grep -q 'systemctl reboot' $W/log"
new; ANSWER='yes\ny\n' rb 5; check "restarts when told to" grep -qx 'systemctl reboot' "$W/log"

notice() { mkdir -p "$W/xdg"; XDG_RUNTIME_DIR=$W/xdg SUNSHINE_ROOT=$R PATH=$W/bin:$PATH "$N" >"$W/out" 2>&1; }
new; notice; check "notice: silent on a normal boot" bash -c "! grep -q notify-send $W/log"
new; booted /dev/mapper/sunroot 'subvol=@/.snapshots/5/snapshot'; notice
check "notice: one notification with number and command" bash -c "[ \$(grep -c ^notify-send $W/log) = 1 ] && grep -q 'restore point 5' $W/log && grep -q 'sudo sunshine-snapshot rollback' $W/log"


# 1: only a complete system is exchanged into @
snap() { echo "$T/@/.snapshots/5/snapshot"; }
for f in etc/fstab usr/lib/systemd/systemd boot/vmlinuz-linux boot/initramfs-linux.img; do
  new; rm "$(snap)/$f"; refuses "no $f" "not a complete system" 5
  new; : > "$(snap)/$f"; refuses "empty $f" "not a complete system" 5
done
new; echo '# nothing' > "$(snap)/etc/fstab"; refuses "fstab with comments only" "not a complete system" 5
new; mv "$(snap)/boot/initramfs-linux.img" "$(snap)/boot/initramfs-linux-lts.img"; refuses "kernel without its own initramfs" "not a complete system" 5

# 2: GRUB's modules go back with the system, its core does not: reinstall it or refuse
grubs() { # platform: the system now and the restore point carry different modules
  mkdir -p "$T/@/boot/grub/$1" "$(snap)/boot/grub/$1" "$(snap)/usr/lib/grub/$1"; echo new > "$T/@/boot/grub/$1/normal.mod"; echo old > "$(snap)/boot/grub/$1/normal.mod"; }
bios() { rmdir "$R/sys/firmware/efi"; mkdir -p "$R/dev"; printf 'xxxxGRUB \0' > "$R/dev/sda"; grubs i386-pc; }
installs() { grep -c '^grub-install ' "$W/log"; }
new; rb 5; check "same GRUB: not reinstalled" [ "$(installs)" = 0 ]
new; grubs x86_64-efi; rb 5; check "EFI, GRUB differs: restored" [ "$rc" = 0 ]
check "EFI: installed from and into the restored system" grep -Eq "^grub-install --target=x86_64-efi --directory=$R/run/sunshine-rollback\.[^/]+/@/usr/lib/grub/x86_64-efi --boot-directory=$R/run/sunshine-rollback\.[^/]+/@/boot --recheck --efi-directory=$R/boot/efi --bootloader-id=SunshineOS$" "$W/log"
check "EFI: a foreign fallback loader is left alone" [ "$(installs)" = 1 ]
new; grubs x86_64-efi; mkdir -p "$R/boot/efi/EFI/BOOT" "$R/boot/efi/EFI/SunshineOS"; echo g > "$R/boot/efi/EFI/BOOT/BOOTX64.EFI"; echo g > "$R/boot/efi/EFI/SunshineOS/grubx64.efi"; rb 5
check "EFI: our fallback loader is refreshed too" grep -q -- '^grub-install .* --removable$' "$W/log"
new; bios; rb 5; check "BIOS, GRUB differs: restored" [ "$rc" = 0 ]
check "BIOS: reinstalled on the disk that has it" grep -Eq '^grub-install --target=i386-pc .*/@/boot --recheck /dev/sda$' "$W/log"
new; bios; echo none > "$R/dev/sda"; refuses "BIOS, no GRUB on the disk" "GRUB" 5
new; bios; printf '%s\n' '/dev/sda disk' '/dev/sdb disk' > "$W/lsblk"; refuses "BIOS, two disks" "GRUB" 5
new; grubs x86_64-efi; echo ext4 > "$W/espfs"; refuses "EFI partition not mounted" "GRUB" 5
new; grubs x86_64-efi; rmdir "$(snap)/usr/lib/grub/x86_64-efi"; refuses "restore point without GRUB" "GRUB" 5
new; grubs x86_64-efi; inject grub-install ''; ANSWER='yes\ny\n' rb 5
check "grub-install fails: reported as failure" [ "$rc" != 0 ]
check "grub-install fails: says not to restart, does not" bash -c "grep -qi 'do not restart' $W/out && ! grep -q 'systemctl reboot' $W/log"

# 3: pacman stays out from the answer until the exchange is done
lck() { echo "$T/@/var/lib/pacman/db.lck"; }
new; stub pidof <<'S'
[ -f "$W/asked" ] && exit 0; : > "$W/asked"; exit 1
S
refuses "pacman started while the question was open" "pacman" 5
new; : > "$(lck)"; refuses "pacman database locked" "db.lck" 5
check "a lock that is not ours is kept" [ -f "$(lck)" ]
new; stub mv <<'S'
[[ "$*" != *--exchange* ]] || cp "$W/top/@/var/lib/pacman/db.lck" "$W/held"
exec /usr/bin/mv "$@"
S
rb 5; check "the lock is held at the exchange" [ -f "$W/held" ]
check "and released in both systems" restored

# 4: a subvolid= next to subvol=/@ is dropped from the copy
for o in 'rw,subvolid=256,subvol=/@' 'subvol=@,subvolid=256,noatime'; do
  new; echo "UUID=x / btrfs $o 0 0" > "$(snap)/etc/fstab"; rb 5; check "$o: restored" [ "$rc" = 0 ]
  check "$o: subvolid stripped in the new system only" bash -c "! grep -q subvolid $T/@/etc/fstab && grep -q subvol= $T/@/etc/fstab && grep -q subvolid $T/@/.snapshots/5/snapshot/etc/fstab"
done
new; echo 'UUID=x / btrfs subvolid=256,subvol=/@home 0 0' > "$(snap)/etc/fstab"; refuses "subvolid with another subvol" "subvolid" 5

# 5: the boot guard of @ counts even when the running system (a restore point) has none
topguard() { guard "$1"; rm "$R/etc/grub.d/15_sunshine_bootguard"; mkdir -p "$T/@/etc/grub.d"; printf x > "$T/@/etc/grub.d/15_sunshine_bootguard"; chmod +x "$T/@/etc/grub.d/15_sunshine_bootguard"; }
new; topguard armed; rm "$R/boot/efi/sunshine/bootstate"; refuses "guard only in @, state unreadable" "/boot/efi" 5

# 7: a cut-off run is repaired at boot, and the boot guard is armed again
for at in '/.snapshots' '/var/lib/machines'; do
  new; before=$(tree); inject mv "$at" KILL; rb 5; rm "$W/inject"; rb --recover
  check "boot recovery after kill at $at" bash -c "[ $rc = 0 ]"; check "boot recovery: @ as before ($at)" [ "$(tree)" = "$before" ]
done
new; guard try2; before=$(tree); inject grub-editenv ' set ' KILL; rb 5; rm "$W/inject"
check "killed with the guard standing down" grep -qx sun_state=good "$R/boot/efi/sunshine/bootstate"
rb --recover; check "boot recovery arms the guard again" grep -qx sun_state=try2 "$R/boot/efi/sunshine/bootstate"
new; guard armed; rb 5; rb --recover; check "after a finished rollback the guard stays down" grep -qx sun_state=good "$R/boot/efi/sunshine/bootstate"
check "no marker is left in the system" [ ! -e "$T/@/.sunshine-rollback-guard" ]
new; rb --recover; check "boot recovery with nothing to do is silent" bash -c "[ $rc = 0 ] && [ ! -s $W/out ]"
new; echo /@_backup_x > "$W/fsroot"; rb --recover; check "boot recovery only on the system in @" bash -c "[ $rc = 0 ] && ! grep -q ^mount $W/log"
U=systemd/sunshine-snapshot-recover.service
check "the boot unit runs the recovery" grep -qx 'ExecStart=/usr/lib/sunshine-snapshot/rollback --recover' "$U"
check "the package enables it" grep -q 'multi-user.target.wants/sunshine-snapshot-recover.service' PKGBUILD
new; d=$(date +%Y%m%d); rb 5; check "backup named year, month, day" bash -c "ls -d $T/@_backup_$d*"

# 6: the notice may be started by XDG autostart and by the compositor: once per login
new; booted /dev/mapper/sunroot 'subvol=@/.snapshots/5/snapshot'; : > "$W/no-daemon"; notice; rm "$W/no-daemon"; : > "$W/log"; notice; notice
check "notice: once, and retried when the first one could not be shown" [ "$(grep -c ^notify-send "$W/log")" = 1 ]

for d in "${ALL[@]}"; do rm -rf -- "${d:?}"; done
echo "rollback: passed $pass, failed $fail"; [ $fail = 0 ]
