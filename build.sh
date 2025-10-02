#!/bin/bash
set -e

# version: date-commit[-dirty]
DATE_PREFIX=$(TZ=UTC git show -s --format=%cd --date=format:%Y-%m-%d HEAD 2>/dev/null)
COMMIT_HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
if [ -n "$DATE_PREFIX" ]; then
    VERSION="$DATE_PREFIX-$COMMIT_HASH"
else
    VERSION="$COMMIT_HASH"
fi

if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    VERSION+="-dirty"
fi

COMMON_FLAGS="-define:REAGENCE_VERSION=$VERSION" # used for building and checking
BUILD_FLAGS="-define:RAYLIB_SHARED=true"
BUILD_FLAGS_LIB="-build-mode:dll"
RUN_PROGRAM=false
RUN_LIB=false
HOT_RELOAD=false # don't build platform layer
META_FLAGS=""
IS_META_DEBUG=false

for arg in "$@"; do
    if [ "$arg" = "--release" ]; then
        OUTPUT_DIR=release
        COMMON_FLAGS+=" -define:REAGENCE_INTERNAL=false"
        BUILD_FLAGS+=" -o:speed -disable-assert"
    elif [ "$arg" = "--debug" ]; then
        COMMON_FLAGS+=" -debug"
    elif [ "$arg" = "--run" ]; then
        RUN_PROGRAM=true
    elif [ "$arg" = "--run-lib" ]; then
        RUN_LIB=true
        BUILD_FLAGS_LIB=""
    elif [ "$arg" = "--hot-reload" ]; then
        HOT_RELOAD=true
    elif [ "$arg" = "--meta-debug" ]; then
        META_FLAGS+=" -debug"
        IS_META_DEBUG=true
    elif [ "$arg" = "--timings" ]; then
        BUILD_FLAGS+=" -show-timings"
    elif [[ "$arg" == * ]]; then
        echo "Unknown argument: $arg"
        exit 1
    fi
done

if [ "$RUN_PROGRAM" = true ] && [ "$RUN_LIB" = true ]; then
    echo "Error: Cannot run both program and library"
    exit 1
fi

BUILD_DIR_BASE="build"
OUT_NAME="out"
BUILD_DIR="$BUILD_DIR_BASE/$OUT_NAME"
BUILD_DIR_LIB="$BUILD_DIR/lib"
BUILD_DIR_BIN="$BUILD_DIR/bin"
SRC_DIR="src"
APP_DIR="app"
LIB_DIR="lib"
APP_SRC_DIR="$SRC_DIR/$APP_DIR"
LIB_SRC_DIR="$SRC_DIR/$LIB_DIR"
GENERATED_DIR="generated"
GENERATED_APP_DIR="$GENERATED_DIR/$APP_DIR"
GENERATED_LIB_DIR="$GENERATED_DIR/$LIB_DIR"
META_DIR="meta"
META_BUILD_DIR="$BUILD_DIR_BASE/$META_DIR"
EXE="reagence.exe"
DLL="reagence_lib.dll"
if [ "$RUN_LIB" = true ]; then
    DLL="reagence_lib.exe"
fi
META_EXE="meta.exe"

mkdir -p "$BUILD_DIR_LIB"
mkdir -p "$BUILD_DIR_BIN"

# use this to not produce a terminal
# SUBSYSTEM=Windows
SUBSYSTEM=Console

VET_FLAGS=" \
-vet-cast \
-vet-semicolon \
-vet-shadowing \
-vet-tabs \
-vet-unused \
-vet-unused-imports \
-vet-unused-variables \
-vet-using-stmt"

export FORCE_COLOR=1

# Check if meta build is needed (if any file in META_DIR is newer than meta.exe or if --meta-debug is set)
if [ ! -f "$META_BUILD_DIR/$META_EXE" ] || [ -n "$(find "$META_DIR" -newer "$META_BUILD_DIR/$META_EXE" 2>/dev/null)" ] || [ "$IS_META_DEBUG" = true ]; then
    echo "Rebuilding meta..."
    rm -rf "$META_BUILD_DIR"
    mkdir -p "$META_BUILD_DIR"
    odin build $META_DIR -out:"$META_BUILD_DIR/$META_EXE" -strict-style $VET_FLAGS $META_FLAGS
fi
if [ "$HOT_RELOAD" = true ]; then
    mkdir -p generated
    $META_BUILD_DIR/$META_EXE $LIB_SRC_DIR $GENERATED_LIB_DIR
else
    $META_BUILD_DIR/$META_EXE $SRC_DIR $GENERATED_DIR
fi

fix_paths() {
    sed "s|/$GENERATED_DIR/|/$SRC_DIR/|g" >&2
}

# NB: There are some cases where ols's formatting doesn't respect -strict-style, which is why it's not enabled
check_with_warnings() {
    odin check "$@" $VET_FLAGS $COMMON_FLAGS 2>&1 | \
        sed -E -e 's/\x1b\[[0-9;]*9?1m[[:space:]]*Error\b:?/\x1b[33mWarning/g' \
               -e "s|/$GENERATED_DIR/|/$SRC_DIR/|g" 1>&2 &
}

# build without style/vet checks
if [ "$HOT_RELOAD" = false ]; then
    odin build $GENERATED_APP_DIR -out:"$BUILD_DIR_BIN/$EXE" -subsystem:$SUBSYSTEM $COMMON_FLAGS $BUILD_FLAGS 2> >(fix_paths)
fi
rm -rf "$BUILD_DIR_LIB"/*.pdb # without this, the linker can't overwrite the PDB file when hot reloading
odin build $GENERATED_LIB_DIR -out:"$BUILD_DIR_LIB/$DLL" $BUILD_FLAGS_LIB $COMMON_FLAGS $BUILD_FLAGS 2> >(fix_paths)

# run checks in background
if [ "$HOT_RELOAD" = false ]; then
    check_with_warnings $GENERATED_APP_DIR
fi
check_with_warnings $GENERATED_LIB_DIR -no-entry-point

# run program if --run flag was provided
if [ "$RUN_PROGRAM" = true ]; then
    PATH=lib "$BUILD_DIR_BIN/$EXE"
elif [ "$RUN_LIB" = true ]; then
    PATH=lib "$BUILD_DIR_LIB/$DLL"
fi
