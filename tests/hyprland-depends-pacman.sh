#!/bin/bash
# How pacman treats the kinds of depends karchy's Hyprland has (D-226), with
# made-up packages, in a throwaway build container (it installs packages):
#   packaging/container/run -- tests/hyprland-depends-pacman.sh
# A range (fakelib>=2.4.134 fakelib<3) takes a newer version of the same
# series, CachyOS's -N.1 rebuilds included, and refuses the next series; a
# series name (fseries55) refuses a release that no longer provides it; and
# the real karchy-update-hold holds both back through a repository, with
# pacman's own messages.
set -uo pipefail
[[ -n ${KARCHY_BUILD_ENV:-} ]] || { echo "Run it in the build container: packaging/container/run -- $0" >&2; exit 2; }
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# make NAME VERSION REL [provides...] -- [depends...]: a package with one file.
make() {
  local name=$1 version=$2 rel=$3 provides=() depends=()
  shift 3
  while (($#)) && [[ $1 != -- ]]; do provides+=("'$1'"); shift; done
  (($#)) && shift
  while (($#)); do depends+=("'$1'"); shift; done
  local dir=$tmp/src/$name-$version-$rel
  mkdir -p "$dir"
  cat >"$dir/PKGBUILD" <<PKG
pkgname=$name
pkgver=$version
pkgrel=$rel
arch=(any)
provides=(${provides[*]})
depends=(${depends[*]})
package() { mkdir -p "\$pkgdir/usr/share/$name"; echo $version >"\$pkgdir/usr/share/$name/version"; }
PKG
  (cd "$dir" && PKGDEST=$tmp/pkgs makepkg -fd >/dev/null 2>&1) || echo "make $name $version failed" >&2
}
pkg() { echo "$tmp/pkgs/$1-any.pkg.tar.zst"; }
install() { sudo pacman -U --noconfirm "$@" 2>&1; }

make fakelib 2.4.134 1
make fakelib 2.4.200 1.1
make fakelib 3.0.0 1
make fseries 5.5.1 1 fseries55
make fseries 5.6.0 1 fseries56
make hyprland 0.57.2 101 -- 'fakelib>=2.4.134' 'fakelib<3' fseries55

install "$(pkg fakelib-2.4.134-1)" "$(pkg fseries-5.5.1-1)" >/dev/null
install "$(pkg hyprland-0.57.2-101)" >/dev/null
check "installed" "$(pacman -Q hyprland 2>&1)" "hyprland 0.57.2-101"

# 1. A newer version of the same series, as CachyOS rebuilds it: taken.
out=$(install "$(pkg fakelib-2.4.200-1.1)")
check "same series" "$(pacman -Q fakelib)" "fakelib 2.4.200-1.1"

# 2. The next series: refused, with the message karchy-update-hold reads.
out=$(install "$(pkg fakelib-3.0.0-1)")
check "next series refused" "$(pacman -Q fakelib)" "fakelib 2.4.200-1.1"
check "next series message" "$(grep -o "installing fakelib (3.0.0-1) breaks dependency 'fakelib<3' required by hyprland" <<<"$out")" \
  "installing fakelib (3.0.0-1) breaks dependency 'fakelib<3' required by hyprland"

# 3. A release that no longer provides the series name: refused.
out=$(install "$(pkg fseries-5.6.0-1)")
check "series name refused" "$(pacman -Q fseries)" "fseries 5.5.1-1"
check "series name message" "$(grep -o "installing fseries (5.6.0-1) breaks dependency 'fseries55' required by hyprland" <<<"$out")" \
  "installing fseries (5.6.0-1) breaks dependency 'fseries55' required by hyprland"

# 4. Through repositories, as karchy update meets it: [karchy] carries this
#    Hyprland, [fakearch] the next series of both and a new demo package.
#    The real karchy-update-hold holds the two libraries, and the rest of
#    the upgrade resolves.
make demo 1 1
make demo 2 1
install "$(pkg demo-1-1)" >/dev/null
mkdir -p "$tmp/karchy" "$tmp/fakearch" "$tmp/db"
cp "$(pkg hyprland-0.57.2-101)" "$tmp/karchy/"
cp "$(pkg fakelib-3.0.0-1)" "$(pkg fseries-5.6.0-1)" "$(pkg demo-2-1)" "$tmp/fakearch/"
repo-add -q "$tmp/karchy/karchy.db.tar.gz" "$tmp/karchy"/*.pkg.tar.zst
repo-add -q "$tmp/fakearch/fakearch.db.tar.gz" "$tmp/fakearch"/*.pkg.tar.zst
cat >"$tmp/pacman.conf" <<CONF
[options]
Architecture = auto
SigLevel = Never
[karchy]
Server = file://$tmp/karchy
[fakearch]
Server = file://$tmp/fakearch
CONF
cp -a /var/lib/pacman/local "$tmp/db/"
cat >"$tmp/pacman" <<WRAP
#!/bin/bash
exec pacman --config $tmp/pacman.conf "\$@"
WRAP
chmod +x "$tmp/pacman"
# As checkupdates syncs its copy: without root, through fakeroot.
fakeroot -- "$tmp/pacman" -Sy --dbpath "$tmp/db" --logfile /dev/null >/dev/null 2>&1 || echo "sync failed" >&2
plain=$("$tmp/pacman" -Sup --noconfirm --dbpath "$tmp/db" --logfile /dev/null 2>&1)
check "plain upgrade stops" "$(grep -c "breaks dependency '\(fakelib<3\|fseries55\)' required by hyprland" <<<"$plain")" "2"
held=$(PACMAN=$tmp/pacman "$root/bin/karchy-update-hold" --dbpath "$tmp/db" | paste -sd' ' -)
check "held" "$held" "fakelib fseries"
rest=$("$tmp/pacman" -Sup --noconfirm --print-format %n --dbpath "$tmp/db" --logfile /dev/null --ignore fakelib,fseries 2>&1)
check "the rest" "$rest" "demo"

echo "hyprland-depends-pacman: $pass passed, $failures failed"
((failures == 0))
