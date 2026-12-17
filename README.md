# sunshine-snapshot

Current version: 0.1.1.

Restore points for Sunshine OS with **one backend per system**. The backend (`snapper` on btrfs, `timeshift` in rsync mode on ext4, xfs, f2fs
and jfs, or `none`) is chosen once by `sunshine-snapshot setup` (the installer runs it), written to `/etc/sunshine/snapshots.conf`, and obeyed
by every hook and tool. Nothing guesses from the installed packages, and both backends are never used for the same transaction.

```
sunshine-snapshot reconcile
sunshine-snapshot status | check | list | create "text" | delete ID | changes A B | restore | backend
sudo sunshine-snapshot rollback [ID]
sudo sunshine-snapshot setup [ROOT]
```

| Setting | Values | Meaning |
|---|---|---|
| `BACKEND` | `snapper`, `timeshift`, `none` | written by `setup` |
| `PRE_UPDATE` | `yes`, `no` | restore point before package transactions |
| `KEEP_PRE` | number | Timeshift: how many "before update" points to keep |
| `ON_FAILURE` | `warn`, `abort` | whether a failed restore point stops the transaction |
| `OFF_REASON` | `setup` | written when `setup` had to choose `none`; retried once the matching tool is installed |

Guarantees:

* A restore point is only reported as made when the tool made it. Otherwise the reason is printed.
* An inconsistent setup (Snapper on ext4, Timeshift on btrfs, missing configuration) is refused with exit code 3.
* A saved choice that cannot belong to the root file system (a converted, copied or restored system) is redone before the next update,
  and by `sunshine-doctor --fix`. A booted snapshot (`overlay` root) is left alone. A `none` that you wrote yourself is respected.
* The unused tool's timers are switched off, and a `timeshift-autosnap` pacman hook is masked on Snapper systems (and unmasked again).
  Snapper's timers stay if you have Snapper configurations for other volumes; your `snap-pac.ini` is saved and restored.
* With `snap-pac` installed, Snapper's paired pre and post snapshots come from snap-pac; this package makes no second set. When the backend is
  not Snapper, snap-pac is switched off through `/etc/snap-pac.ini`.
* The pacman hooks do nothing in the live session.

`snapper`, `snap-pac`, `timeshift` and `btrfs-assistant` are optional dependencies on purpose: they are mainstream packages, owned and updated
by pacman, and Sunshine does not replace them.

## When the desktop is broken

From a terminal (Ctrl+Alt+F3), or after starting a restore point from the boot menu:

```
sudo sunshine-snapshot rollback        # the restore point this start came from
sudo sunshine-snapshot rollback 12     # or any other one (sudo snapper -c root list)
```

Snapper on btrfs with the `@` layout only. The restore point is copied, the subvolumes inside `@` (`.snapshots` among them) move into
the copy, and the copy is exchanged with `@` in one rename. The system from before stays as `@_backup_<year><month><day><time>`; delete it
yourself once you are satisfied. A pending boot guard try is switched off, and pacman's database is locked until the exchange is done.
When GRUB's modules differ in the restore point, GRUB is reinstalled from it (UEFI and BIOS). A `subvolid=` next to `subvol=/@` on the `/`
line of its `fstab` is dropped from the copy. A run that was cut off is repaired at the next boot (`sunshine-snapshot-recover.service`)
or by the next `rollback ID`.
It refuses the live medium, a restore point without `fstab`, systemd, kernel and initramfs, a separate `/boot`, `/` mounted by `subvolid=`
alone, a GRUB it could not reinstall, and any directory in the way that is not empty.
After starting a restore point, a notification says which one it is and how to keep it.
`lib/sunshine-snapshot/rollback` is adapted from Garuda's snapper-tools (Copyright (C) the Garuda Linux developers) and is GPL-3.0-only.

Tests (no root needed, nothing outside a temporary directory is touched): `tests/run.sh`

## Licence

Code: GPL-3.0-or-later, see [LICENSE](LICENSE).

## Few restore points, a short boot menu (0.2.0)

Garuda's way. Every restore point adds one GRUB entry per kernel and per initramfs, so a system with four kernels and fallback images shows
eight entries per restore point, and GRUB loads a menu of hundreds of entries badly. Two things keep it short:

- **Snapper's limits** follow Garuda's template (`/etc/snapper/config-templates/garuda` when `snapper-support` is installed, the same numbers
  otherwise): ten numbered restore points, five important ones, a few hourly and daily ones, no timeline of its own, all cleaned up.
  `sunshine-snapshot setup` sets them, `sunshine-snapshot tune` brings an existing system there (`tune --check` only reports), and the package
  runs it when it is installed or updated. Restore points made without a clean-up tag are never removed by Snapper: tools that make one must
  say `-c number`.
- **`GRUB_BTRFS_LIMIT="10"`** (`/etc/default/grub-btrfs/config.d/30-sunshine-limit.cfg`, yours to edit): the menu lists the newest ten.
