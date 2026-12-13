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
    # Zig 0.17.1 bundles Clang 22, which removed -mevex512 and rejects it as an unknown option.
    [[ " $CFLAGS $CXXFLAGS " != *mevex512* ]] || { echo "$host must not pass removed Clang option -mevex512"; exit 1; }
    echo "PASS pacman env $host"
); done
