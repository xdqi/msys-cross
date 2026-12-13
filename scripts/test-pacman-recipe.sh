#!/usr/bin/env bash
# Check the pacman recipe's compiler environment without building its dependencies.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export BOOTSTRAP_PREFIX="$scratch/bootstrap" INSTALL_PREFIX="$scratch/install" DEPS="$scratch/deps"
export srcdir="$scratch"
for host in linux darwin; do (
    export PKGDEST="$scratch/out-$host" BUILDDIR="$scratch/build-$host" SRCDEST="$scratch/src-$host" LOGDEST="$scratch/log-$host"
    # shellcheck disable=SC1090
    source "$root/scripts/env-$host.sh"
    # shellcheck disable=SC1090
    source "$root/pkgs/msys-cross-pacman/PKGBUILD"
    [[ " $CFLAGS " == *" -fbracket-depth=512 "* ]] || { echo "$host lost the shared Zig flags"; exit 1; }
    if [[ "$ZIG_TARGET" == x86_64-* ]]; then
        # OpenSSL's AVX-512 intrinsics need 512-bit vectors with current Clang.
        [[ " $CFLAGS $CXXFLAGS " == *" -mevex512 "* && " $CXXFLAGS " == *" -mevex512 "* ]] || {
            echo "$host CFLAGS/CXXFLAGS lack -mevex512"; exit 1; }
    else
        [[ " $CFLAGS $CXXFLAGS " != *mevex512* ]] || { echo "$host is not x86-64"; exit 1; }
    fi
    echo "PASS pacman env $host"
); done
