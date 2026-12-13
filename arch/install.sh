#!/usr/bin/env bash
# Arch / CachyOS / Omarchy: install the patched libfprint for the Goodix 27c6:55a4.
#   arch/install.sh            prebuilt package from arch/out (or a Release) if its
#                              libraries match this system, else build with makepkg
#   arch/install.sh --source   always build locally
#   arch/install.sh --binary   prebuilt only (refuse if libraries differ)
# Also installs a pacman hook that warns when a library update breaks the driver.
# Nothing here touches the sensor; pairing is tools/pair_psk.py (once, ever).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(dirname "$here")"
pkgname=libfprint-goodixtls-55a4
mode="${1:-auto}"; mode="${mode#--}"

command -v pacman >/dev/null || { echo "pacman not found: this installer is for Arch-based distros"; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "only x86_64"; exit 1; }
if command -v lsusb >/dev/null && ! lsusb -d 27c6:55a4 >/dev/null; then
  echo "no 27c6:55a4 reader on USB; this package is only for that reader"; exit 1
fi

github_repo=f360c4/fingerprint-goodix-55a4-lenovo-fedora

# Whether a prebuilt package fits THIS system is decided dynamically, not from a
# static list: every shared library the packaged libfprint links against (readelf
# NEEDED, which pins exact sonames like libopencv_core.so.501) must be resolvable
# on the target. A rolling update that bumps a soname simply makes the prebuilt
# not fit, and we build from source instead — so any distro state is handled.
prebuilt_fits() {
  local pkg="$1" tmp so lib missing=0
  command -v readelf >/dev/null || return 2   # cannot check -> do not trust
  tmp=$(mktemp -d) || return 2
  if ! tar -xf "$pkg" -C "$tmp" usr/lib/libfprint-2.so.2.0.0 2>/dev/null; then
    rm -rf "$tmp"; return 2
  fi
  so="$tmp/usr/lib/libfprint-2.so.2.0.0"
  while read -r lib; do
    [ -z "$lib" ] && continue
    ldconfig -p | grep -qF "	$lib (" || { echo "system lacks $lib (needed by $(basename "$pkg"))"; missing=1; }
  done < <(readelf -d "$so" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p')
  rm -rf "$tmp"
  return "$missing"
}

# Try every prebuilt package we have (out/ and out/<tag>/ for downloaded releases), newest first.
pick_prebuilt() {
  local candidate
  for candidate in $(find "$here/out" -name "${pkgname}-*-x86_64.pkg.tar.zst" 2>/dev/null | sort -Vr); do
    prebuilt_fits "$candidate" && { pkg="$candidate"; return 0; }
  done
  return 1
}

# Nothing local fits: fetch the .pkg.tar.zst assets of the last releases and retry.
fetch_release_prebuilt() {
  local url tag got=0
  command -v curl >/dev/null || return 1
  for url in $(curl -fsSL --max-time 20 "https://api.github.com/repos/$github_repo/releases?per_page=5" 2>/dev/null \
    | grep -o 'https://[^"]*-x86_64\.pkg\.tar\.zst' | sort -u); do
    # releases share asset file names -> keep each under its tag so they cannot overwrite
    tag=$(basename "$(dirname "$url")")
    mkdir -p "$here/out/$tag"
    [ -f "$here/out/$tag/$(basename "$url")" ] && continue
    curl -fL --max-time 300 -o "$here/out/$tag/$(basename "$url")" "$url" 2>/dev/null && got=1
  done
  [ $got -eq 1 ]
}

pkg=""
case "$mode" in
  auto)
    if pick_prebuilt || { fetch_release_prebuilt && pick_prebuilt; }; then mode=binary; else mode=source; fi ;;
  binary)
    pick_prebuilt || { fetch_release_prebuilt && pick_prebuilt; } || { echo "no prebuilt package fits this system; use --source"; exit 1; } ;;
  source) ;;
  *) echo "usage: $0 [--source|--binary]"; exit 1 ;;
esac

sudo -v || exit 1
sudo pacman -S --needed --noconfirm fprintd usbutils || exit 1
if [ "$mode" = source ]; then
  echo "== building with makepkg"
  sudo pacman -S --needed --noconfirm --asdeps base-devel meson ninja pkgconf glib2-devel gobject-introspection gtk-doc || exit 1
  work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
  cp "$here/PKGBUILD" "$repo"/rpm/patches/00*.patch "$work/"
  tarball=libfprint-TheWeirdDev-55b4-experimental-c1937b9.tar.xz
  if [ -f "$repo/vendor/jith-55a4/driver/upstream/$tarball" ]; then
    cp "$repo/vendor/jith-55a4/driver/upstream/$tarball" "$work/"
  else
    curl -fL -o "$work/$tarball" "https://github.com/jith/goodix-55a4-fingerprint/raw/e8ee5bc/driver/upstream/$tarball" || exit 1
  fi
  (cd "$work" && makepkg -f --noconfirm) || { echo "build failed"; exit 1; }
  pkg=$(ls -1 "$work"/${pkgname}-*-x86_64.pkg.tar.zst | head -1)
fi
echo "== installing $(basename "$pkg") (replaces libfprint)"
sudo pacman -U --noconfirm --ask 4 "$pkg" || exit 1

hook=goodix-55a4-libfprint-check
sudo install -Dm755 "$here/pacman-hook/$hook.sh" "/usr/local/libexec/$hook.sh"
sudo install -Dm644 "$here/pacman-hook/$hook.hook" "/etc/pacman.d/hooks/$hook.hook"
sudo systemctl restart fprintd 2>/dev/null
if ldd /usr/lib/libfprint-2.so.2 | grep -q "not found"; then
  echo "installed library cannot resolve its dependencies:"; ldd /usr/lib/libfprint-2.so.2 | grep "not found"; exit 1
fi
pacman -Q "$pkgname"
echo "Installed. Reader already paired? -> tools/enroll.sh ; then arch/enable-sudo.sh"
echo "Not paired yet (fprintd logs 'Invalid device PSK')? -> read DOSSIER-PSK.md, then sudo tools/run_pair_captured.sh"
