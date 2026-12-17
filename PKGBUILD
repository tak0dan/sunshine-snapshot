# Maintainer: tak0dan
pkgname=sunshine-snapshot
pkgver=0.3.2
pkgrel=1
pkgdesc="Restore points for Sunshine OS: one configured backend (Snapper or Timeshift), obeyed by every pacman hook"
arch=('any')
url="https://github.com/tak0dan/sunshine-snapshot"
license=('GPL-3.0-or-later' 'GPL-3.0-only')
depends=('bash' 'util-linux' 'coreutils>=9.5' 'sed' 'grep' 'gawk' 'diffutils' 'procps-ng')
optdepends=('snapper: restore points on btrfs' 'snap-pac: paired snapshots around updates on btrfs' 'btrfs-assistant: graphical restore tool on btrfs'
            'timeshift: restore points on ext4, xfs, f2fs and jfs' 'grub-btrfs: boot into a btrfs snapshot'
            'btrfs-progs: rollback from a terminal' 'libnotify: the notice after starting a restore point'
            'grub: reinstalled by rollback when the restore point has another version')
makedepends=('git')
install=sunshine-snapshot.install
backup=('etc/default/grub-btrfs/config.d/30-sunshine-limit.cfg')
source=("$pkgname::git+$url.git#tag=v$pkgver")
sha256sums=('SKIP')

check() { "$srcdir/$pkgname/tests/run.sh"; }

package() {
  cd "$srcdir/$pkgname"
  install -Dm755 bin/sunshine-snapshot "$pkgdir/usr/bin/sunshine-snapshot"
  install -Dm755 bin/sunshine-snapshots-setup "$pkgdir/usr/bin/sunshine-snapshots-setup"
  install -Dm755 bin/sunshine-snapshot-notice "$pkgdir/usr/bin/sunshine-snapshot-notice"
  install -Dm755 lib/sunshine-snapshot/rollback "$pkgdir/usr/lib/sunshine-snapshot/rollback"
  install -Dm644 -t "$pkgdir/etc/xdg/autostart" xdg/sunshine-snapshot-notice.desktop
  install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" hooks/*.hook
  install -Dm644 -t "$pkgdir/usr/lib/systemd/system" systemd/*
  install -d "$pkgdir/usr/lib/systemd/system/multi-user.target.wants"
  ln -s ../sunshine-snapshot-recover.service "$pkgdir/usr/lib/systemd/system/multi-user.target.wants/sunshine-snapshot-recover.service"
  install -Dm644 grub-btrfs/30-sunshine-limit.cfg "$pkgdir/etc/default/grub-btrfs/config.d/30-sunshine-limit.cfg"
  install -Dm644 README.md "$pkgdir/usr/share/doc/$pkgname/README.md"
}
