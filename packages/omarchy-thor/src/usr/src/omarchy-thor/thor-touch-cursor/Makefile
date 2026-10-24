# Build thor-touch-cursor.so against the installed Hyprland headers (0.56.x).
# Invoked from packages/omarchy-thor/PKGBUILD build().
PLUGIN = thor-touch-cursor.so
CXX ?= g++
# makepkg exports CXXFLAGS, so ?= never applies. Append C++23; Hyprland 0.56
# headers use std::expected, std::print, and string_view::contains.
override CXXFLAGS += -std=c++23 -Wall -Wextra -Wno-unused-parameter -fPIC -shared
# Arch hyprland installs headers under /usr/include/hyprland and hyprland.pc.
PKG_CFLAGS := $(shell pkg-config --cflags hyprland hyprutils hyprlang aquamarine pixman-1 libdrm 2>/dev/null)
PKG_LIBS   := $(shell pkg-config --libs hyprutils 2>/dev/null)

all: $(PLUGIN)

$(PLUGIN): main.cpp
	$(CXX) $(CXXFLAGS) $(PKG_CFLAGS) -o $@ $< $(PKG_LIBS)

clean:
	rm -f $(PLUGIN)

.PHONY: all clean
