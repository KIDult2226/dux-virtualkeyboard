#!/bin/sh
set -eu
CXX="${CXX:-g++}"
"$CXX" -O2 -fPIC -shared -std=c++20 \
    $(pkg-config --cflags Fcitx5Core Fcitx5Module Fcitx5Utils) \
    duximefocus.cpp \
    $(pkg-config --libs Fcitx5Core Fcitx5Module Fcitx5Utils) \
    -o libduximefocus.so
