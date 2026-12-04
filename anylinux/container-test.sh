#!/bin/sh
# Cross-distro smoke test for the anylinux Euphonica AppImage.
#
# Runs inside a clean distribution container with the AppImage mounted under
# /app.  The anylinux build ships its own glibc and dynamic loader, so this
# verifies that the bundle really runs without the build host's libraries.
#
# Debian 11 and Alpine are intentionally not part of the CI matrix: Debian 12
# replaces Debian 11, and Alpine/musl testing is skipped by request.
set -eu

# Install just enough to run the GUI headlessly.  The AppImage brings GTK,
# mesa (llvmpipe) and everything else itself.
if command -v apt-get >/dev/null 2>&1; then
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -qq
	apt-get install -y -qq xvfb xauth dbus >/dev/null
elif command -v dnf >/dev/null 2>&1; then
	dnf install -y xorg-x11-server-Xvfb xorg-x11-xauth dbus-tools >/dev/null
elif command -v pacman >/dev/null 2>&1; then
	pacman-key --init >/dev/null 2>&1 || true
	pacman-key --populate archlinux >/dev/null 2>&1 || true
	pacman -Sy --noconfirm --needed xorg-server-xvfb xorg-xauth dbus >/dev/null
fi

app=$(ls /app/*.AppImage | head -n 1)
[ -n "$app" ] || {
	echo "no AppImage found under /app" >&2
	exit 1
}

cd /tmp
rm -rf squashfs-root
"$app" --appimage-extract >/dev/null

echo "--- bundled MPD"
APPDIR="$PWD/squashfs-root" ./squashfs-root/bin/mpd --version

echo "--- GUI smoke test (xvfb, software GL, minimised)"
log=$(mktemp)
set +e
if command -v dbus-run-session >/dev/null 2>&1; then
	dbus-run-session -- xvfb-run -a -s "-screen 0 1280x800x24" \
		env APPIMAGE_EXTRACT_AND_RUN=1 \
		LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
		timeout 40 "$app" --minimized >"$log" 2>&1
else
	xvfb-run -a -s "-screen 0 1280x800x24" \
		env APPIMAGE_EXTRACT_AND_RUN=1 \
		LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
		timeout 40 "$app" --minimized >"$log" 2>&1
fi
rc=$?
set -e

case "$rc" in
	0) echo "application exited cleanly before the timeout" ;;
	124) echo "application stayed alive for the timeout (expected)" ;;
	*)
		echo "GUI smoke test failed (rc=$rc)" >&2
		cat "$log" >&2
		exit "$rc"
		;;
esac

# Catch the failure modes that do not necessarily change the exit status.  A
# missing MPD/PipeWire is expected here, so do not treat ordinary errors as
# fatal.
if grep -Eq "panicked at|non-unwinding panic|Could not load resources|Unable to bind the text domain" "$log"; then
	echo "GUI smoke test found a fatal error in the log" >&2
	cat "$log" >&2
	exit 1
fi

echo "--- done"
