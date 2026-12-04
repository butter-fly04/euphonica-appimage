#!/bin/sh
# Deploy the Euphonica + MPD installation with quick-sharun and turn it into an
# AppImage that works on any Linux distribution (glibc and musl).
set -eu

ARCH=$(uname -m)
VERSION=$(cat /tmp/euphonica-version)
REPO=${GITHUB_REPOSITORY:-butter-fly04/euphonica-appimage}

export ARCH VERSION
export OUTPATH=./dist
export OUTNAME="Euphonica-${VERSION}-anylinux-${ARCH}.AppImage"
export ADD_HOOKS="self-updater.hook"
export UPINFO="gh-releases-zsync|${REPO%/*}|${REPO#*/}|latest|*anylinux*${ARCH}.AppImage.zsync"
export ICON=/usr/share/icons/hicolor/scalable/apps/io.github.htkhiem.Euphonica.svg
export DESKTOP=/usr/share/applications/io.github.htkhiem.Euphonica.desktop
export STARTUPWMCLASS=io.github.htkhiem.Euphonica
export GTK_FIX_NONSENSE=1
export DEPLOY_PIPEWIRE=1

# Euphonica's compile-time /tmp paths are created by our own hook.  quick-sharun
# sources every *.hook in AppDir/bin from the generated AppRun.
mkdir -p ./AppDir/bin
cp -v ./anylinux/euphonica-paths.hook ./AppDir/bin/

# Deploy the application, the bundled MPD, and the data quick-sharun cannot
# infer from the binaries (the app's own resource/flags tree and the icon theme
# used by libadwaita).  Arch ships only the Adwaita theme, not Adwaita-dark.
quick-sharun \
	/usr/bin/euphonica \
	/usr/bin/mpd \
	/usr/share/euphonica \
	/usr/share/icons/Adwaita

# Turn the AppDir into an AppImage (also writes the .zsync update file).
quick-sharun --make-appimage

# Smoke-test the result under xvfb.  Euphonica falls back to its JSON settings
# backend when dconf is not available, so no session bus is required.  Start
# minimised: the onboarding wizard eagerly enumerates PipeWire devices and the
# upstream code unwraps a failed connection, which panics on a host without a
# running PipeWire daemon.
if command -v dbus-run-session >/dev/null 2>&1; then
	dbus-run-session -- quick-sharun --test ./dist/*.AppImage --minimized
else
	quick-sharun --test ./dist/*.AppImage --minimized
fi
