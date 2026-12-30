#!/bin/bash

aptget_update() {
    if [ ! -z $1 ]; then
        echo ""
        echo "Retrying apt-get update..."
        echo ""
    fi
    output=$(sudo apt-get update 2>&1)
    echo "$output"
    if [[ $output == *[WE]:\ * ]]; then
        return 1
    fi
}
aptget_update || aptget_update retry || aptget_update retry

set -e

sudo apt-get -qq install libfreetype6-dev liblcms2-dev python3-tk ghostscript libffi-dev libjpeg-turbo-progs libopenjp2-7-dev cmake imagemagick libharfbuzz-dev libfribidi-dev libtiff5-dev libxcb1-dev netpbm xvfb

# Polish locale for Tests/test_locale.py ("polish" aliases pl_PL.ISO-8859-2)
sudo locale-gen pl_PL pl_PL.UTF-8

pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' --upgrade pip
# Travis virtualenvs ship newer preinstalled numpy/pytest (numpy>=1.24 drops np.bool,
# pytest 8 drops pytest.warns(None)); remove them so the time machine resolves release-era versions
pip uninstall -y numpy pytest pytest-cov
# release-era setuptools: newer egg-install stubs break `import PIL._imaging` on PyPy 3.6
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' "setuptools==47.3.1"
PYTHONOPTIMIZE=0 pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' cffi
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' coverage
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' olefile
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' -U pytest
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' -U pytest-cov
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' pyroma
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' test-image-results
pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' numpy
if [[ $TRAVIS_PYTHON_VERSION == 3.* ]]; then
    # arm64, ppc64le, s390x CPUs:
    # "ERROR: Could not find a version that satisfies the requirement pyqt5"
    if [[ $TRAVIS_CPU_ARCH == "amd64" ]]; then
        sudo apt-get -qq install libxcb-xinerama0 pyqt5-dev-tools
        pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' pyqt5
    fi
    # PyQt5 publishes no arm64 wheel, but bionic's python3-pyqt5 is built for the
    # same CPython 3.6 ABI as the Travis 3.6 virtualenv: install it and link only
    # the PyQt5 package and the sip module into the virtualenv's site-packages.
    if [[ $TRAVIS_CPU_ARCH == "arm64" && $TRAVIS_PYTHON_VERSION == "3.6" ]]; then
        sudo apt-get -qq install python3-pyqt5 python3-sip libxcb-xinerama0
        SITE_PACKAGES=$(python -c "import sysconfig; print(sysconfig.get_paths()['purelib'])")
        ln -sfn /usr/lib/python3/dist-packages/PyQt5 "$SITE_PACKAGES/PyQt5"
        for f in /usr/lib/python3/dist-packages/sip*.so /usr/lib/python3/dist-packages/sipconfig*.py; do
            if [ -e "$f" ]; then ln -sf "$f" "$SITE_PACKAGES/"; fi
        done
        ls -l "$SITE_PACKAGES" | grep -i -E "pyqt|sip"
        python -c "import sip; from PyQt5.QtCore import QT_VERSION_STR, PYQT_VERSION_STR; from PyQt5.QtGui import QImage; print('PyQt5', PYQT_VERSION_STR, 'Qt', QT_VERSION_STR)"
    fi
fi

# docs only on Python 3.8
if [ "$TRAVIS_PYTHON_VERSION" == "3.8" ]; then pip install --index-url 'https://:2020-06-30T10:43:17.228801Z@time-machines-pypi.sealsecurity.io/' -r requirements.txt; fi

# webp
pushd depends && ./install_webp.sh && popd

# libimagequant
pushd depends && ./install_imagequant.sh && popd

# raqm
pushd depends && ./install_raqm.sh && popd

# extra test images
pushd depends && ./install_extra_test_images.sh && popd

# optional test tools/libraries the suite exercises: Ghostscript (EPS tests),
# Netpbm (GIF _save_netpbm tests), raqm (ImageFont layout tests)
echo "Ghostscript $(gs --version)"
echo "Netpbm: $(command -v ppmquant) $(command -v ppmtogif)"
ls -l /usr/lib/libraqm*
