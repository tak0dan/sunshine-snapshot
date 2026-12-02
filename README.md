# sunshine-snapshot

Current version: 0.1.1.

Restore points for Sunshine OS with **one backend per system**. The backend (`snapper` on btrfs, `timeshift` in rsync mode on ext4, xfs, f2fs
and jfs, or `none`) is chosen once by `sunshine-snapshot setup` (the installer runs it), written to `/etc/sunshine/snapshots.conf`, and obeyed
by every hook and tool. Nothing guesses from the installed packages, and both backends are never used for the same transaction.

```
sunshine-snapshot reconcile
sunshine-snapshot status | check | list | create "text" | delete ID | changes A B | restore | backend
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

Tests (no root needed, nothing outside a temporary directory is touched): `tests/run.sh`

## Licence

Code: GPL-3.0-or-later, see [LICENSE](LICENSE).
