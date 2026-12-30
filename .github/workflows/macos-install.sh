#!/bin/bash

set -e

# Seal: the macos-15-intel image already ships libtiff, webp, little-cms2, freetype
# (and jpeg-turbo, a libtiff dependency) and cmake; installing or upgrading them, or
# openjpeg/openblas, compiles a dozen formulae from source (no bottles for this
# image). Only install what is missing and has a bottle.
for formula in libtiff jpeg-turbo libimagequant webp little-cms2 freetype; do
    if ! brew list --versions "$formula"; then
        brew install "$formula"
    fi
done
# openjpeg 2.3.1, zlib 1.2.11 and libtiff 4.1.0 (the release-era versions, from
# pillow-depends) into /opt/seal-deps; test.yml points JPEG2K_ROOT/ZLIB_ROOT/TIFF_ROOT
# there, so they come ahead of /usr/local/lib in setup.py's search. Homebrew openjpeg
# has no bottle (would compile cmake, doxygen, ...); depends/install_openjpeg.sh
# installs to /usr, which SIP protects. Pillow 7.2.0's setup.py does not search the
# macOS SDK for zlib, and its tests fail against Homebrew's current zlib (2-part
# version string) and libtiff 4.7 (tag/ICC/rational handling).
PILLOW_DEPENDS=https://raw.githubusercontent.com/python-pillow/pillow-depends/503ff2ff53e2f0446aa06a4a6c6cb17361b108e2
sudo mkdir -p /opt/seal-deps
pushd depends
curl -fsSL --retry 5 -o openjpeg-2.3.1.tar.gz $PILLOW_DEPENDS/openjpeg-2.3.1.tar.gz
tar -xzf openjpeg-2.3.1.tar.gz
(cd openjpeg-2.3.1 && cmake -DCMAKE_INSTALL_PREFIX=/opt/seal-deps -DCMAKE_BUILD_TYPE=Release -DBUILD_CODEC=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5 . > /dev/null && make -j4 > /dev/null && sudo make install)
curl -fsSL --retry 5 -o zlib-1.2.11.tar.xz $PILLOW_DEPENDS/zlib-1.2.11.tar.xz
tar -xJf zlib-1.2.11.tar.xz
# zutil.h redefines fdopen() against current macOS SDKs; predefine it
(cd zlib-1.2.11 && CFLAGS="-O2 -Dfdopen=fdopen" ./configure --prefix=/opt/seal-deps && make -j4 && sudo make install)
curl -fsSL --retry 5 -o tiff-4.1.0.tar.gz $PILLOW_DEPENDS/tiff-4.1.0.tar.gz
tar -xzf tiff-4.1.0.tar.gz
(cd tiff-4.1.0 && ./configure --prefix=/opt/seal-deps --disable-dependency-tracking --with-zlib-include-dir=/opt/seal-deps/include --with-zlib-lib-dir=/opt/seal-deps/lib --disable-lzma --disable-zstd --disable-webp --disable-jbig > /dev/null && make -j4 > /dev/null && sudo make install > /dev/null)
# freetype 2.10.1 (release era; the Windows build uses 2.10.2): the raqm layout tests
# (test_imagefontctl ttb/x_max) exceed their reference-image thresholds against
# Homebrew's freetype 2.14. Pillow, harfbuzz and raqm all link this one. It uses the
# zlib 1.2.11 above (freetype's bundled zlib copy does not compile with current clang).
curl -fsSL --retry 5 -o freetype-2.10.1.tar.gz $PILLOW_DEPENDS/freetype-2.10.1.tar.gz
tar -xzf freetype-2.10.1.tar.gz
(cd freetype-2.10.1 && ZLIB_CFLAGS="-I/opt/seal-deps/include" ZLIB_LIBS="-L/opt/seal-deps/lib -lz" ./configure --prefix=/opt/seal-deps --with-zlib=yes --with-bzip2=no --with-png=no --with-harfbuzz=no --with-brotli=no > /dev/null && make -j4 > /dev/null && sudo make install > /dev/null)
ls -l /opt/seal-deps/lib
popd

# raqm: Pillow dlopens libraqm.dylib at run time and passes it its own FT_Face, so
# raqm must use the same freetype Pillow links (2.10.1 above). Homebrew has no Intel
# bottles for fribidi/harfbuzz/libraqm, and conda's raqm brings a second freetype, so
# build fribidi 1.0.9 and harfbuzz 2.6.8 (the versions winbuild/build_prepare.py pins)
# and raqm 0.7.0 (depends/install_raqm.sh) from source into /opt/seal-raqm against
# that freetype (see below for where libraqm is linked so dlopen finds it).
# Pillow itself does not link raqm.
# HB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR: harfbuzz 2.6.8's hb.hh turns warnings that
# current Xcode clang emits into errors; -Wno-error likewise for raqm 0.7.0's -Werror
# (current clang's -Wtautological-overlap-compare fires in raqm.c).
RAQM_PREFIX=/opt/seal-raqm
sudo mkdir -p $RAQM_PREFIX
sudo chown "$(whoami)" $RAQM_PREFIX
(
    set -e
    export PKG_CONFIG_PATH="$RAQM_PREFIX/lib/pkgconfig:/opt/seal-deps/lib/pkgconfig"
    echo "raqm build: freetype $(pkg-config --modversion freetype2) from $(pkg-config --variable=libdir freetype2)"
    mkdir -p /tmp/seal-raqm-src && cd /tmp/seal-raqm-src
    curl -fsSL --retry 5 -o fribidi-1.0.9.tar.xz https://github.com/fribidi/fribidi/releases/download/v1.0.9/fribidi-1.0.9.tar.xz
    tar -xJf fribidi-1.0.9.tar.xz
    (cd fribidi-1.0.9 && ./configure --prefix=$RAQM_PREFIX --disable-dependency-tracking --disable-debug > /dev/null && make -j4 > /dev/null && make install > /dev/null)
    curl -fsSL --retry 5 -o harfbuzz-2.6.8.tar.xz https://github.com/harfbuzz/harfbuzz/releases/download/2.6.8/harfbuzz-2.6.8.tar.xz
    tar -xJf harfbuzz-2.6.8.tar.xz
    (cd harfbuzz-2.6.8 && CPPFLAGS="-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR" ./configure --prefix=$RAQM_PREFIX --disable-dependency-tracking --with-freetype=yes --with-glib=no --with-gobject=no --with-cairo=no --with-fontconfig=no --with-icu=no --with-graphite2=no --with-coretext=no --enable-introspection=no > /dev/null && make -j4 > /dev/null && make install > /dev/null)
    curl -fsSL --retry 5 -o raqm-0.7.0.tar.gz $PILLOW_DEPENDS/raqm-0.7.0.tar.gz
    tar -xzf raqm-0.7.0.tar.gz
    (cd raqm-0.7.0 && CFLAGS="-O2 -Wno-error" ./configure --prefix=$RAQM_PREFIX --disable-dependency-tracking > /dev/null && make -j4 > /dev/null && make install > /dev/null)
)
# _imagingft.c's setraqm() dlopens the leaf names "libraqm.so.0", then "libraqm.dylib".
# For this Python, dyld's leaf-name search tries the name relative to the working
# directory and then only /usr/lib (SIP-protected; /usr/local/lib and $HOME/lib are not
# searched). A failed first dlopen also leaves an error pending that setraqm()'s
# dlerror() check later reads as failure. So link libraqm.so.0 into the repository
# root, the working directory .ci/test.sh and selftest.py run from: the first dlopen
# then succeeds and no error is pending.
ln -sf $RAQM_PREFIX/lib/libraqm.0.dylib "$GITHUB_WORKSPACE/libraqm.so.0"
ls -l "$GITHUB_WORKSPACE/libraqm.so.0"
otool -L $RAQM_PREFIX/lib/libraqm.0.dylib $RAQM_PREFIX/lib/libharfbuzz.0.dylib

# Ghostscript and Netpbm for the EPS and GIF (_save_netpbm) tests: Homebrew has no
# Intel bottles for them; conda-forge publishes osx-64 binaries. Install them into an
# isolated micromamba env and expose ONLY gs, ppmquant and ppmtogif through wrapper
# scripts; the env's bin is put on PATH inside the wrappers alone (for perl and the
# netpbm programs ppmquant/ppmtogif call: pnmquant, pnmcolormap, pnmremap, pamtogif),
# and its lib/include never reach PATH, CPPFLAGS or LDFLAGS, so Pillow links none of
# the env's libraries.
SEAL_TOOLS=$HOME/seal-tools
mkdir -p $SEAL_TOOLS/bin $SEAL_TOOLS/wrappers
curl -fsSL --retry 5 -o $SEAL_TOOLS/bin/micromamba https://github.com/mamba-org/micromamba-releases/releases/download/2.0.5-0/micromamba-osx-64
chmod +x $SEAL_TOOLS/bin/micromamba
MAMBA_ROOT_PREFIX=$SEAL_TOOLS/root $SEAL_TOOLS/bin/micromamba create -y -p $SEAL_TOOLS/env \
    --override-channels -c conda-forge ghostscript=10.08.0 netpbm=10.86.51
for tool in gs ppmquant ppmtogif; do
    printf '#!/bin/sh\nPATH="%s/env/bin:$PATH" exec "%s/env/bin/%s" "$@"\n' "$SEAL_TOOLS" "$SEAL_TOOLS" "$tool" > $SEAL_TOOLS/wrappers/$tool
    chmod +x $SEAL_TOOLS/wrappers/$tool
done
cat $SEAL_TOOLS/wrappers/ppmquant
echo "$SEAL_TOOLS/wrappers" >> "$GITHUB_PATH"
echo "Ghostscript $($SEAL_TOOLS/wrappers/gs --version)"
$SEAL_TOOLS/wrappers/ppmquant --version 2>&1 | head -3
$SEAL_TOOLS/wrappers/ppmtogif --version 2>&1 | head -3

# Polish locale for Tests/test_locale.py: macOS has pl_PL.ISO8859-2 but no "polish"
# alias, and /usr/share/locale is on the read-only system volume. libc reads locales
# from $PATH_LOCALE when set, so mirror /usr/share/locale and add the alias there;
# test.yml sets PATH_LOCALE for the Test step only.
mkdir -p $HOME/seal-locale
for d in /usr/share/locale/*; do ln -sf "$d" $HOME/seal-locale/; done
ln -sfn /usr/share/locale/pl_PL.ISO8859-2 $HOME/seal-locale/polish
ls -l $HOME/seal-locale/polish/
echo "SEAL_PATH_LOCALE=$HOME/seal-locale" >> "$GITHUB_ENV"

PYTHONOPTIMIZE=0 pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' cffi
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' coverage
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' olefile
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' -U pytest
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' -U pytest-cov
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' pyroma
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' test-image-results

# numpy installs from a binary wheel (1.18.5 on 3.5, 1.19.0 on 3.6-3.8), so the
# openblas brew formula and ~/.numpy-site.cfg are not needed
# Qt bindings so the ImageQt tests run (abi3 wheel, no compile)
pip install --only-binary :all: --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' PyQt5
pip install --only-binary numpy --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' numpy "setuptools<=47.3.2"

# extra test images
pushd depends && ./install_extra_test_images.sh && popd
