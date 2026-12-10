#!/bin/sh
# Compila F3 (Fight Flash Fraud, GPL v3) desde el codigo fuente: f3write y f3read como
# binarios universales (arm64 + x86_64) en CaobaApp/Vendor/f3, que el proyecto copia
# dentro de la app como recurso opcional. Sin esta carpeta la app se compila igual, pero
# el modulo «Comprobar tarjeta» no puede funcionar.
#
# En macOS solo funcionan f3write y f3read (f3probe, f3fix y f3brew son de Linux). Les hace
# falta argp, la libreria de opciones de glibc: se compila argp-standalone (GNU Library GPL v2 o posterior) como
# libreria estatica con un config.h hecho a mano para macOS (sus scripts de configuracion
# piden meson o autotools, que no hacen falta para siete ficheros .c).
#
# Junto a los binarios (dentro de la app) deja:
#   VERSION         version de F3
#   COPYING         licencia GPL v3 de F3
#   LICENSE-argp    aviso de licencia de argp-standalone
# Y en CaobaApp/Vendor/f3-source (fuera de la app) el codigo fuente exacto de F3 y de argp,
# mas este script, que Tools/make-release.sh adjunta a cada release.
#
# Uso: Tools/build-f3.sh
set -eu

F3_VERSION="10.0"
F3_SHA256="ce54275b7793f97391583ede33c1d87590901d8da20cce604b1f07a029aefc67"
ARGP_VERSION="1.5.0"
ARGP_SHA256="c29eae929dfebd575c38174f2c8c315766092cec99a8f987569d0cad3c6d64f6"
# Misma version minima que la app (project.yml).
MIN_MACOS="14.0"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/CaobaApp/Vendor/f3"
SOURCES="$ROOT/CaobaApp/Vendor/f3-source"
WORK="$ROOT/build/f3"
F3_TAR="f3-$F3_VERSION.tar.gz"
ARGP_TAR="argp-standalone-$ARGP_VERSION.tar.gz"

if [ -f "$DEST/VERSION" ] && [ "$(cat "$DEST/VERSION")" = "$F3_VERSION" ] &&
   [ -x "$DEST/f3write" ] && [ -x "$DEST/f3read" ] && [ -f "$SOURCES/$F3_TAR" ]; then
  echo "F3 $F3_VERSION ya esta en $DEST"
  exit 0
fi

# Xcode: si xcode-select apunta a las Command Line Tools, usamos la app.
if ! xcodebuild -version >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

rm -rf "$WORK"
mkdir -p "$WORK/src"

# Descarga un fichero y comprueba su suma; si no coincide, para.
download() {
  url="$1"; file="$2"; sum="$3"
  echo "Descargando $file..."
  curl -sSL -o "$WORK/src/$file" "$url"
  echo "$sum  $WORK/src/$file" | shasum -a 256 -c - >/dev/null || {
    echo "La suma de comprobacion de $file no coincide; descarga descartada." >&2
    exit 1
  }
}

download "https://github.com/AltraMayor/f3/archive/refs/tags/v$F3_VERSION.tar.gz" "$F3_TAR" "$F3_SHA256"
download "https://github.com/argp-standalone/argp-standalone/archive/refs/tags/$ARGP_VERSION.tar.gz" "$ARGP_TAR" "$ARGP_SHA256"

# config.h de argp para macOS: lo que tiene el sistema (asprintf, strndup, flockfile…) y lo
# que no (mempcpy, strchrnul: se compilan los de argp; strchrnul solo llega en macOS 15.4).
write_argp_config() {
  cat >"$1/config.h" <<'EOF'
#define HAVE_CONFIG_H 1
#define HAVE_ALLOCA_H 1
#define HAVE_LIMITS_H 1
#define HAVE_UNISTD_H 1
#define HAVE_ASPRINTF 1
#define HAVE_STRNDUP 1
#define HAVE_STRCASECMP 1
#define HAVE_STRCHRNUL 0
#define HAVE_MEMPCPY 0
#define HAVE_DECL_PROGRAM_INVOCATION_NAME 0
#define HAVE_DECL_PROGRAM_INVOCATION_SHORT_NAME 0
#define HAVE_DECL_FWRITE_UNLOCKED 0
#define HAVE_DECL_CLEARERR_UNLOCKED 0
#define HAVE_DECL_FEOF_UNLOCKED 0
#define HAVE_DECL_FERROR_UNLOCKED 0
#define HAVE_DECL_FFLUSH_UNLOCKED 0
#define HAVE_DECL_FGETS_UNLOCKED 0
#define HAVE_DECL_FPUTC_UNLOCKED 0
#define HAVE_DECL_FPUTS_UNLOCKED 0
#define HAVE_DECL_FLOCKFILE 1
#define HAVE_DECL_PUTC_UNLOCKED 1
#define NORETURN __attribute__ ((__noreturn__))
#define PRINTF_STYLE(f, a) __attribute__ ((__format__ (__printf__, f, a)))
#define UNUSED __attribute__ ((__unused__))
EOF
}

# Compila argp y F3 para una arquitectura y deja f3write y f3read en $WORK/<arch>/.
build_arch() {
  arch="$1"
  echo "-- Compilando para $arch"
  dir="$WORK/$arch"
  mkdir -p "$dir/argp-obj"
  flags="-arch $arch -mmacosx-version-min=$MIN_MACOS -O2"

  # argp como libreria estatica de esta arquitectura.
  tar xzf "$WORK/src/$ARGP_TAR" -C "$dir"
  argp="$dir/argp-standalone-$ARGP_VERSION"
  write_argp_config "$argp"
  for file in argp-ba argp-eexst argp-fmtstream argp-help argp-parse argp-pv argp-pvh strchrnul mempcpy; do
    clang $flags -w -DHAVE_CONFIG_H=1 -I"$argp" -c "$argp/$file.c" -o "$dir/argp-obj/$file.o" ||
      { echo "Fallo al compilar argp ($arch): $file.c" >&2; exit 1; }
  done
  ar rcs "$dir/libargp.a" "$dir"/argp-obj/*.o

  # F3: solo f3write y f3read (el objetivo «all» de su Makefile).
  tar xzf "$WORK/src/$F3_TAR" -C "$dir"
  (cd "$dir/f3-$F3_VERSION" &&
    make CC=clang ARGP=/nonexistent \
      CFLAGS="$flags -std=c17 -I$argp" LDFLAGS="-arch $arch -mmacosx-version-min=$MIN_MACOS -L$dir -largp" \
      >"$dir/f3-make.log" 2>&1) || {
    echo "Fallo al compilar F3 ($arch); mira $dir/f3-make.log" >&2
    exit 1
  }
  cp "$dir/f3-$F3_VERSION/build/f3write" "$dir/f3-$F3_VERSION/build/f3read" "$dir/"
}

build_arch arm64
build_arch x86_64

echo "-- Binarios universales"
rm -rf "$DEST" "$SOURCES"
mkdir -p "$DEST" "$SOURCES"
for tool in f3write f3read; do
  lipo -create "$WORK/arm64/$tool" "$WORK/x86_64/$tool" -output "$DEST/$tool"
  lipo -info "$DEST/$tool"
  # Que no dependan de librerias de fuera del sistema (Homebrew, etc.).
  if otool -L "$DEST/$tool" | grep -E "^[[:space:]]+/" | grep -v -E "^[[:space:]]+/(usr/lib|System)/" >/dev/null; then
    echo "$tool enlaza librerias que no son del sistema:" >&2
    otool -L "$DEST/$tool" >&2
    exit 1
  fi
done

# Licencias, version y codigo fuente exacto para cumplir la GPL.
echo "$F3_VERSION" >"$DEST/VERSION"
cp "$WORK/arm64/f3-$F3_VERSION/LICENSE" "$DEST/COPYING"
cat >"$DEST/LICENSE-argp" <<EOF
argp-standalone $ARGP_VERSION (https://github.com/argp-standalone/argp-standalone)
Copyright (C) 1995-2004 Free Software Foundation, Inc.
Libreria de opciones de la GNU C Library, separada para usarla fuera de glibc.
Se distribuye bajo la GNU Library General Public License, version 2 o posterior.
Esta enlazada de forma estatica en f3write y f3read; su codigo fuente exacto va adjunto
a cada release de CAOBA (argp-standalone-$ARGP_VERSION.tar.gz), junto con el de F3.
EOF
cp "$WORK/src/$F3_TAR" "$WORK/src/$ARGP_TAR" "$SOURCES/"
# Para que quien descargue el codigo sepa como se compilaron los binarios.
cp "$0" "$SOURCES/build-f3.sh"

"$DEST/f3write" --version | head -1
echo "Listo: $DEST"
