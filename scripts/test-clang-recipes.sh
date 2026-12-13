#!/usr/bin/env bash
# Exercise the Clang recipe build arguments and wrapper packaging without building LLVM.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

check_wrapper() (
    export srcdir="$root/pkgs/msys-cross-clang"
    # shellcheck disable=SC1090
    source "$root/scripts/env-linux.sh"
    # shellcheck disable=SC1090
    source "$srcdir/PKGBUILD"
    local target=$1 triple=$2 pkgdir="$scratch/pkg-$1"
    "package_msys-cross-$target"
    local cfg="$pkgdir/etc/clang/$target.cfg"
    local include="<CFGDIR>/../../libexec/msys-cross-clang/lib/clang/${pkgver%%.*}/include"
    grep -Fx -- "-idirafter $include" "$cfg" >/dev/null || {
        echo "Missing Clang $pkgver resource headers in $target.cfg" >&2
        return 1
    }
    test -L "$pkgdir/bin/$triple-clang"
    echo "PASS wrapper $target $pkgver"
)

check_build() (
    local host=$1
    unset MSYS_CROSS_BUILD MSYS_CROSS_DUMPSPECS INSTALL_ARCH
    export BOOTSTRAP_PREFIX="$scratch/bootstrap" INSTALL_PREFIX="$scratch/install" DEPS="$scratch/deps"
    export srcdir="$scratch/build-$host"
    mkdir -p "$srcdir" "$DEPS/include" "$DEPS/lib"
    # shellcheck disable=SC1090
    source "$root/scripts/env-$host.sh"
    # shellcheck disable=SC1090
    source "$root/pkgs/msys-cross-clang/PKGBUILD"
    mkdir -p "$srcdir/$_srcname"

    local cmake_n=0 ninja_n=0
    # Stubbed commands invoked by the sourced PKGBUILD's build().
    # shellcheck disable=SC2317
    cmake() {
        cmake_n=$((cmake_n + 1))
        printf '%s\n' "$@" > "$srcdir/cmake-$cmake_n.args"
    }
    # shellcheck disable=SC2317
    ninja() {
        ninja_n=$((ninja_n + 1))
        printf '%s\n' "$@" > "$srcdir/ninja-$ninja_n.args"
    }
    build

    [[ $cmake_n == 2 && $ninja_n == 2 ]] || {
        echo "$host expected 2 cmake and 2 ninja calls, got $cmake_n / $ninja_n" >&2
        return 1
    }
    # LLVM 23 enables CMake PCH on LLVMSupport and dependents, which breaks
    # sccache distributed builds (-Xclang -emit-pch overrides -E; -include-pch
    # cannot be distributed). Both stages must disable PCH.
    for n in 1 2; do
        grep -Fxq -- '-DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON' "$srcdir/cmake-$n.args" || {
            echo "$host stage $n missing -DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON" >&2
            return 1
        }
    done
    grep -Fxq -- "-DLLVM_NATIVE_TOOL_DIR=$srcdir/build-native/bin" "$srcdir/cmake-2.args"
    grep -Fxq -- "-DCMAKE_AR=$root/scripts/zigar" "$srcdir/cmake-2.args"
    grep -Fxq -- "-DCMAKE_RANLIB=$root/scripts/zigranlib" "$srcdir/cmake-2.args"
    if [[ $host == darwin ]]; then
        grep -Fxq -- '-DCMAKE_SYSTEM_NAME=Darwin' "$srcdir/cmake-2.args"
        grep -Fxq -- '-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON' "$srcdir/cmake-2.args"
    else
        ! grep -Fxq -- '-DCMAKE_SYSTEM_NAME=Darwin' "$srcdir/cmake-2.args"
    fi
    grep -Fxq -- 'llvm-tblgen' "$srcdir/ninja-1.args"
    grep -Fxq -- 'clang-tblgen' "$srcdir/ninja-1.args"
    grep -Fxq -- 'llvm-min-tblgen' "$srcdir/ninja-1.args"
    grep -Fxq -- 'clang' "$srcdir/ninja-2.args"
    grep -Fxq -- 'lld' "$srcdir/ninja-2.args"
    echo "PASS build $host $pkgver"
)

check_wrapper clang64 x86_64-w64-mingw32
check_wrapper clangarm64 aarch64-w64-mingw32
check_build linux
check_build darwin
