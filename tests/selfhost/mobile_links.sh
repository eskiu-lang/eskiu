#!/usr/bin/env bash
# Select a real SDK explicitly. The LLD check exercises Mach-O without SDK imports.
set -euo pipefail
cd "$(dirname "$0")/../.."
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CLANG="$work/no-clang"
unset ESKIU_TARGET_CC
cat >"$work/api.esk" <<'SRC'
extern int puts(string text);
export int eskiu_sdk_probe() { return puts("Eskiu"); }
SRC
echo 'export int eskiu_sdk_probe() { return 42; }' >"$work/pure.esk"
echo 'extern int absent_eskiu_symbol(); export int probe(){return absent_eskiu_symbol();}' >"$work/bad.esk"

# Use a fixed command name because the candidate splits driver strings on spaces.
export PATH="$work:$PATH"
cat >"$work/sdk-driver" <<'SH'
#!/bin/sh
set -eu
if test -n "${NDK_DRIVER:-}"; then
    exec "$NDK_DRIVER" "$@"
fi
exec xcrun --sdk "$APPLE_SDK" cc -target "$APPLE_TARGET" -isysroot "$APPLE_SYSROOT" "$@"
SH
chmod +x "$work/sdk-driver"
unset NDK_DRIVER
case ${1:-} in
android)
    case "$(uname -s)" in
        Linux) host=linux-x86_64 ;;
        Darwin) host=darwin-x86_64 ;;
        *) exit 2 ;;
    esac
    tools="${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/$host/bin"
    export ESKIU_TARGET_CC=sdk-driver
    for arch in aarch64 x86_64; do
        target=$arch-linux-android24
        export NDK_DRIVER="$tools/$target-clang"
        [[ -x "$NDK_DRIVER" ]]
        "$driver" --target "$target" -O2 "$work/api.esk" --link-arg -Wl,-z,defs -o "$work/libprobe.so"
        "$tools/llvm-readelf" --dyn-syms --wide "$work/libprobe.so" >"$work/syms"
        grep -E 'GLOBAL .* [0-9]+ eskiu_sdk_probe$' "$work/syms"
        grep -E 'UND puts@LIBC' "$work/syms"
        if "$driver" --target "$target" "$work/bad.esk" --link-arg -Wl,-z,defs -o "$work/bad.so" 2>"$work/err"; then exit 1; fi
        grep -q absent_eskiu_symbol "$work/err"
        for mode in --asan --ubsan; do
            "$driver" --target "$target" -O2 "$mode" tests/selfhost/sanitizers/stack.esk -o "$work/app"
            "$tools/llvm-readobj" --file-headers --notes --needed-libs --program-headers "$work/app" >"$work/elf"
            grep -Fx "Arch: $arch" "$work/elf"
            grep -q 'NT_ANDROID_TYPE_IDENT' "$work/elf"
            grep -q '0000: 18000000' "$work/elf"  # API 24
            grep -q 'PT_INTERP' "$work/elf"
            grep -q 'libc.so' "$work/elf"
            if [[ $mode == --asan ]]; then
                grep -Fq "libclang_rt.asan-$arch-android.so" "$work/elf"
            else
                "$tools/llvm-objdump" -d "$work/app" >"$work/dis"
                grep -Eq '[[:space:]](brk|ud[12])' "$work/dis"
            fi
            echo "ok  Android NDK $target $mode link"
        done
    done
    ;;
apple|macho)
    for spec in iphoneos:ios:15.0 xros:xros:1.0; do
        IFS=: read -r sdk platform version <<<"$spec"
        target="arm64-apple-$platform$version"
        out="$work/libprobe.dylib"
        if [[ $1 == apple ]]; then
            export APPLE_SDK="$sdk" APPLE_TARGET="$target" ESKIU_TARGET_CC=sdk-driver
            APPLE_SYSROOT=$(xcrun --sdk "$sdk" --show-sdk-path)
            export APPLE_SYSROOT
            "$driver" --target "$target" -O2 "$work/api.esk" -o "$out"
            xcrun otool -L "$out" >"$work/deps"
            grep -q libSystem "$work/deps"
            xcrun nm -gU "$out" >"$work/syms"
            grep -q ' _eskiu_sdk_probe$' "$work/syms"
            xcrun vtool -show-build "$out" >"$work/load"
            # vtool says VISIONOS for xros.
            grep -Eiq "platform[[:space:]]+(${platform}|${platform/xros/visionos})\$" "$work/load"
            if "$driver" --target "$target" "$work/bad.esk" -o "$work/bad.dylib" 2>"$work/err"; then exit 1; fi
            grep -q absent_eskiu_symbol "$work/err"
            for mode in --asan --ubsan; do
                "$driver" --target "$target" "$mode" -O2 tests/selfhost/sanitizers/stack.esk -o "$work/app"
                xcrun lipo "$work/app" -verify_arch arm64
                if [[ "$mode" == --asan ]]; then
                    xcrun otool -L "$work/app" >"$work/runtime"
                    grep -q 'libclang_rt.asan' "$work/runtime"
                fi
            done
            echo "ok  $sdk SDK link"
        else
            "$driver" --target "$target" -O2 -c "$work/pure.esk" -o "$work/pure.o"
            "${LD64_LLD:-ld64.lld}" -arch arm64 -platform_version "$platform" "$version" "$version" \
                -dylib "$work/pure.o" -o "$out"
            "${LLVM_OBJDUMP:-llvm-objdump}" --macho --private-headers "$out" >"$work/load"
            grep -Eq "platform[[:space:]]+$platform" "$work/load"
            grep -Fq "minos $version" "$work/load"
            echo "ok  $target Mach-O only, no SDK"
        fi
    done
    ;;
*) echo "usage: $0 android|apple|macho" >&2; exit 2 ;;
esac
