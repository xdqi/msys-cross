#!/usr/bin/env bash
# Exercise the actual wrapper packaging functions without building LLVM.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
srcdir="$root/pkgs/msys-cross-clang"
source "$root/scripts/env-linux.sh"
source "$srcdir/PKGBUILD"

check_wrapper() {
    local target=$1 triple=$2 pkgdir="$scratch/$1"
    "package_msys-cross-$target"
    local cfg="$pkgdir/etc/clang/$target.cfg"
    local include="<CFGDIR>/../../libexec/msys-cross-clang/lib/clang/${pkgver%%.*}/include"
    grep -Fx -- "-idirafter $include" "$cfg" >/dev/null || {
        echo "Missing Clang $pkgver resource headers in $target.cfg" >&2
        return 1
    }
    test -L "$pkgdir/bin/$triple-clang"
    echo "PASS $target $pkgver"
}

check_wrapper clang64 x86_64-w64-mingw32
check_wrapper clangarm64 aarch64-w64-mingw32
