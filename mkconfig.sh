#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

OUT_DIR_PRESET=0
CLANG_BIN_PRESET=0
JOBS_PRESET=0
if [[ -v OUT_DIR ]]; then
    INLINE_OUT_DIR="$OUT_DIR"
    OUT_DIR_PRESET=1
fi
if [[ -v CLANG_BIN ]]; then
    INLINE_CLANG_BIN="$CLANG_BIN"
    CLANG_BIN_PRESET=1
fi
if [[ -v JOBS ]]; then
    INLINE_JOBS="$JOBS"
    JOBS_PRESET=1
fi

# Optional local overrides. build.env is ignored by git.
if [[ -f "./build.env" ]]; then
    # shellcheck disable=SC1091
    source "./build.env"
fi

if (( OUT_DIR_PRESET)); then OUT_DIR="$INLINE_OUT_DIR"; fi
if (( CLANG_BIN_PRESET)); then CLANG_BIN="$INLINE_CLANG_BIN"; fi
if (( JOBS_PRESET)); then JOBS="$INLINE_JOBS"; fi

CLANG_BIN="${CLANG_BIN:-}"
OUT_DIR="${OUT_DIR:-out}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1')}"
BUILD=0
if (( $# > 1 )); then
    echo "error: expected at most one option" >&2
    exit 2
fi

case "${1:-}" in
    "")
        ;;
    --build)
        BUILD=1
        ;;
    -h|--help)
        printf 'Usage: CLANG_BIN=/path/to/clang/bin OUT_DIR=out %s [--build]\n' "$0"
        printf 'Set JOBS to control parallelism when using --build.\n'
        exit 0
        ;;
    *)
        echo "error: unknown option: $1" >&2
        echo "Usage: CLANG_BIN=/path/to/clang/bin OUT_DIR=out $0 [--build]" >&2
        exit 2
        ;;
esac

if (( BUILD )); then
    if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
        echo "error: JOBS must be a positive integer" >&2
        exit 2
    fi
fi

if [[ -z "$CLANG_BIN" ]] && command -v clang >/dev/null 2>&1; then
    CLANG_BIN="$(dirname "$(command -v clang)")"
fi

if [[ -n "$CLANG_BIN" ]]; then
    if [[ -d "$CLANG_BIN" ]]; then
        CLANG_PATH="$CLANG_BIN/clang"
    else
        CLANG_PATH="$CLANG_BIN"
        CLANG_BIN="$(dirname "$CLANG_BIN")"
    fi
    if [[ ! -x "$CLANG_PATH" ]]; then
        echo "error: CLANG_BIN must point to a Clang binary or its toolchain directory" >&2
        exit 1
    fi
    export PATH="$CLANG_BIN:$PATH"
fi

if ! command -v clang >/dev/null 2>&1; then
    echo "error: clang not found; add it to PATH or set CLANG_BIN" >&2
    exit 1
fi

make O="$OUT_DIR" ARCH=arm64 LLVM=1 LLVM_IAS=1 vendor/bengal-perf_defconfig
./scripts/kconfig/merge_config.sh -m -O "$OUT_DIR" "$OUT_DIR/.config" \
    arch/arm64/configs/vendor/xiaomi/spes.config \
    arch/arm64/configs/asano.config \
    arch/arm64/configs/vendor/asano.config \
    arch/arm64/configs/frozen-opts.config >/dev/null
make O="$OUT_DIR" ARCH=arm64 LLVM=1 LLVM_IAS=1 olddefconfig >/dev/null

echo "SUSFS: $(grep -c '^CONFIG_KSU_SUSFS' "$OUT_DIR/.config") options"
grep -E "CONFIG_(KSU_SUSFS=|DEFAULT_IOSCHED|PSI=)" "$OUT_DIR/.config"

if (( BUILD )); then
    make O="$OUT_DIR" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j"$JOBS" Image modules
fi
