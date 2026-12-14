#!/usr/bin/env bash
# Exercise the inherited GCC recipes without building or installing compilers.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

check_recipe() (
    host=$1
    variant=$2
    triple=$3
    recipe=gcc
    [[ $variant != cygwin ]] || recipe=cygwin-gcc
    unset MSYS_CROSS_DUMPSPECS MSYS_CROSS_BUILD gcc_cv_as gcc_cv_ld gcc_cv_objdump
    export MSYS_CROSS_TARGET=$variant
    export BOOTSTRAP_PREFIX="$scratch/bootstrap" INSTALL_PREFIX="$scratch/install" DEPS="$scratch/deps"
    export srcdir="$scratch/$host-$variant"
    mkdir -p "$srcdir" "$BOOTSTRAP_PREFIX/usr/lib/w32api" "$BOOTSTRAP_PREFIX/specs-helper/bin"
    cd "$srcdir" || exit 1
    # shellcheck disable=SC1090
    source "$root/scripts/env-$host.sh"
    # shellcheck disable=SC1090
    source "$root/pkgs/msys-cross-$recipe/PKGBUILD"
    : "${pkgver:?missing pkgver}" "${pkgrel:?missing pkgrel}" "${pkgname[0]:?missing pkgname}"
    mkdir "gcc-$pkgver"
    cat > "gcc-$pkgver/configure" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > configure.args
printf '%s\n' "$CFLAGS" "$CXXFLAGS" > flags
printf '%s\n' "$gcc_cv_as" "$gcc_cv_ld" "$gcc_cv_objdump" > tools
EOF
    chmod +x "gcc-$pkgver/configure"
    # The sourced recipe calls this stub from build().
    # shellcheck disable=SC2317
    make() { printf '%s\n' "$@" > make.args; }
    helper="$BOOTSTRAP_PREFIX/specs-helper/bin/$triple"
    for tool in gcc as ld objdump; do
        ln -sf /bin/false "$helper-$tool"
    done
    build

    cd "$srcdir/gcc-build-$triple" || exit 1
    grep -Fxq -- "--target=$triple" configure.args
    grep -Fxq -- "--host=$MSYS_CROSS_HOST" configure.args
    grep -Fxq -- "--prefix=$srcdir/stage" configure.args
    grep -Fxq -- "--with-gmp=$DEPS" configure.args
    grep -Fxq -- '--enable-threads=posix' configure.args
    [[ $(grep -c -- '-fbracket-depth=512' flags) == 2 ]]
    [[ $(grep -c '^--with-pkgversion=' configure.args) == 1 ]]
    [[ $(tail -1 make.args) == all-gcc ]]
    case $variant in
        cygwin) grep -Fxq -- '--enable-version-specific-runtime-libs' configure.args ;;
        *) grep -Fxq -- '--disable-version-specific-runtime-libs' configure.args ;;
    esac
    case $variant in
        mingw64|ucrt64)
            grep -Fxq -- '--enable-languages=c,c++,lto,fortran' configure.args
            [[ ${pkgname[1]} == "msys-cross-$variant-gcc-fortran" ]] ;;
        *) grep -Fxq -- '--enable-languages=c,c++,lto' configure.args ;;
    esac
    if [[ $host == darwin ]]; then
        grep -Fxq "GCC_FOR_TARGET=$helper-gcc" make.args
        diff -u <(printf '%s\n' "$helper-as" "$helper-ld" "$helper-objdump") tools
    else
        [[ $(wc -l < make.args) == 2 ]]
    fi
    echo "PASS $host $variant $pkgver-$pkgrel"
)

check_fortran_package() (
    local variant=$1 triple=$2 want_dep=$3
    unset MSYS_CROSS_DUMPSPECS MSYS_CROSS_BUILD
    export MSYS_CROSS_TARGET=$variant
    export BOOTSTRAP_PREFIX="$scratch/bootstrap-f-$variant" INSTALL_PREFIX="$scratch/install-f-$variant" DEPS="$scratch/deps"
    export srcdir="$scratch/pkg-src-$variant"
    export pkgdir="$scratch/pkg-out-$variant"
    mkdir -p "$srcdir" "$pkgdir" "$BOOTSTRAP_PREFIX"
    # shellcheck disable=SC1090
    source "$root/scripts/env-linux.sh"
    # shellcheck disable=SC1090
    source "$root/pkgs/msys-cross-gcc/PKGBUILD"
    mkdir -p "$srcdir/gcc-build-$triple/gcc"
    : > "$srcdir/gcc-build-$triple/gcc/f951"
    # Stub make and copy_sysroot_pkg to model MSYS2 GCC 16 gcc-fortran layout.
    # shellcheck disable=SC2317
    make() { :; }
    # shellcheck disable=SC2317
    copy_sysroot_pkg() {
        local dst=$3
        local idir="$dst/$variant/lib/gcc/x86_64-w64-mingw32/$pkgver"
        mkdir -p "$idir/finclude" "$idir/include"
        : > "$idir/libgfortran.spec"
        : > "$idir/finclude/ieee_arithmetic.mod"
        : > "$idir/include/ISO_Fortran_binding.h"
        : > "$idir/libcaf_single.a"
        : > "$idir/f951.exe"
    }

    "package_msys-cross-$variant-gcc-fortran"

    local dep found=0
    for dep in "${depends[@]}"; do
        [[ $dep == "$want_dep" ]] && found=1
    done
    [[ $found == 1 ]] || {
        echo "FAIL $variant fortran depends missing $want_dep: ${depends[*]}" >&2
        return 1
    }
    test -f "$pkgdir/lib/gcc/$triple/$pkgver/libgfortran.spec" || {
        echo "FAIL $variant fortran missing package-root lib/gcc/$triple/$pkgver/libgfortran.spec" >&2
        return 1
    }
    test -f "$pkgdir/lib/gcc/$triple/$pkgver/finclude/ieee_arithmetic.mod" || {
        echo "FAIL $variant fortran missing package-root finclude/ieee_arithmetic.mod" >&2
        return 1
    }
    test -f "$pkgdir/lib/gcc/$triple/$pkgver/libcaf_single.a" || {
        echo "FAIL $variant fortran missing package-root libcaf_single.a" >&2
        return 1
    }
    if find "$pkgdir" -name '*.exe' | grep -q .; then
        echo "FAIL $variant fortran leaked Windows .exe files" >&2
        return 1
    fi
    echo "PASS fortran package $variant ($want_dep)"
)

for system in linux darwin; do
    check_recipe "$system" mingw64 x86_64-w64-mingw32
    check_recipe "$system" mingw32 i686-w64-mingw32
    check_recipe "$system" ucrt64 x86_64-w64-mingw32ucrt
    check_recipe "$system" cygwin x86_64-pc-cygwin
done
check_fortran_package mingw64 x86_64-w64-mingw32 mingw-w64-x86_64-libgfortran
check_fortran_package ucrt64 x86_64-w64-mingw32ucrt mingw-w64-ucrt-x86_64-libgfortran
