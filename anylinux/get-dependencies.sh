#!/bin/sh
# Install the build dependencies for the anylinux (quick-sharun) AppImage and
# build Euphonica plus a minimal MPD into /usr.  Runs inside the Arch Linux
# container prepared by pkgforge-dev/anylinux-setup-action.
set -eu

ARCH=$(uname -m)
: "${EUPHONICA_TAG:?EUPHONICA_TAG must be set}"

# bindgen needs libclang.so; Arch ships it in /usr/lib with the clang package.
export LIBCLANG_PATH=/usr/lib
if command -v clang >/dev/null 2>&1; then
	export BINDGEN_EXTRA_CLANG_ARGS="-resource-dir $(clang -print-resource-dir)"
fi

echo "Installing package dependencies..."
echo "---------------------------------------------------------------"
pacman -Syu --noconfirm --needed \
	base-devel git meson ninja rust clang pkgconf gettext python \
	gtk4 libadwaita libpipewire pipewire-audio \
	alsa-lib libsecret openssl sqlite libwebp \
	flac libvorbis opus mpg123 libid3tag libsoxr zlib \
	appstream desktop-file-utils glib2 gdk-pixbuf2 librsvg \
	gtk-update-icon-cache adwaita-icon-theme hicolor-icon-theme \
	shared-mime-info glib-networking ca-certificates libproxy \
	dbus wget curl tar xz \
	xorg-server-xvfb xorg-xauth

# ---------------------------------------------------------------------------
# Euphonica
# ---------------------------------------------------------------------------
echo "Building Euphonica ${EUPHONICA_TAG}..."
echo "---------------------------------------------------------------"
SRC=/tmp/euphonica-src
rm -rf "$SRC"
git clone --depth 1 --branch "$EUPHONICA_TAG" \
	https://github.com/htkhiem/euphonica.git "$SRC"
cd "$SRC"

# Relocate the two compile-time paths to fixed /tmp locations.  The anylinux
# hook (anylinux/euphonica-paths.hook) points them at the mounted AppDir at
# launch time.  Doing this before Cargo runs is safer than patching the linked
# Rust binary, where string literals may be partly folded into immediates.
python3 - src/meson.build <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
text = text.replace(
    "conf.set_quoted('LOCALEDIR', get_option('prefix') / get_option('localedir'))",
    "conf.set_quoted('LOCALEDIR', '/tmp/.euph-locale')",
)
text = text.replace(
    "conf.set_quoted('PKGDATADIR', pkgdatadir)",
    "conf.set_quoted('PKGDATADIR', '/tmp/.euphonica-data')",
)
assert "'/tmp/.euphonica-data'" in text, "PKGDATADIR replacement failed"
assert "'/tmp/.euph-locale'" in text, "LOCALEDIR replacement failed"
path.write_text(text, encoding="utf-8")
PY

meson setup build --prefix=/usr --buildtype=release -Dprofile=default
meson compile -C build
meson install -C build --no-rebuild
glib-compile-schemas /usr/share/glib-2.0/schemas || true

# The AppImage filename uses the project version, matching the Fedora build.
version=$(sed -n \
	"s/^[[:space:]]*version[[:space:]]*:[[:space:]]*'\([^']*\)'.*/\1/p" \
	meson.build | head -n 1)
[ -n "$version" ] || version=unknown
printf '%s\n' "$version" > /tmp/euphonica-version

# ---------------------------------------------------------------------------
# Minimal MPD (Standalone Mode)
# ---------------------------------------------------------------------------
echo "Building minimal MPD..."
echo "---------------------------------------------------------------"
MPD_VERSION=0.24.15
MPD_SHA256=448172fcd26aa6eb8bfe95c998cf7bd612ae6beaf5ba54f2cbf984d0249d3de4
MPD_TARBALL=/tmp/mpd-$MPD_VERSION.tar.gz
MPD_SRC=/tmp/MPD-$MPD_VERSION

if [ ! -s "$MPD_TARBALL" ]; then
	curl -fL --retry 3 -o "$MPD_TARBALL" \
		"https://github.com/MusicPlayerDaemon/MPD/archive/refs/tags/v$MPD_VERSION.tar.gz"
fi
echo "$MPD_SHA256  $MPD_TARBALL" | sha256sum -c -

rm -rf "$MPD_SRC"
tar -xzf "$MPD_TARBALL" -C /tmp
cd "$MPD_SRC"

# Keep only what Euphonica uses:
#   decoders: FLAC, Vorbis, Opus, MP3; tag reader: ID3
#   resampler: SoXr; outputs: PipeWire, ALSA, FIFO; storage: SQLite + zlib
# Everything else (FFmpeg, fluidsynth, HTTP, UPnP, D-Bus, systemd, ...) off.
meson setup build --prefix=/usr --buildtype=release \
	-Ddocumentation=disabled -Dmanpages=false -Dhtml_manual=false -Ddoxygen=false \
	-Dsyslog=enabled -Dio_uring=disabled -Ddaemon=false -Dsystemd=disabled \
	-Dtest=false -Dfuzzer=false \
	-Ddatabase=true -Dupnp=disabled -Dlibmpdclient=disabled -Dneighbor=false \
	-Dudisks=disabled -Dwebdav=disabled \
	-Dcdio_paranoia=disabled -Dcurl=disabled -Dmms=disabled -Dnfs=disabled \
	-Dsmbclient=disabled -Dqobuz=disabled \
	-Dbzip2=disabled -Diso9660=disabled -Dzzip=disabled \
	-Did3tag=enabled -Dchromaprint=disabled \
	-Dadplug=disabled -Daudiofile=disabled -Dfaad=disabled -Dffmpeg=disabled \
	-Dflac=enabled -Dfluidsynth=disabled -Dgme=disabled -Dmad=disabled \
	-Dmikmod=disabled -Dmodplug=disabled -Dopenmpt=disabled -Dmpcdec=disabled \
	-Dmpg123=enabled -Dopus=enabled -Dsidplay=disabled -Dsndfile=disabled \
	-Dtremor=disabled -Dvorbis=enabled -Dwavpack=disabled -Dwildmidi=disabled \
	-Dvorbisenc=disabled -Dlame=disabled -Dtwolame=disabled -Dshine=disabled \
	-Dwave_encoder=true \
	-Dlibsamplerate=disabled -Dsoxr=enabled \
	-Dalsa=enabled -Dao=disabled -Dfifo=true -Dhttpd=false -Djack=disabled \
	-Dopenal=disabled -Doss=disabled -Dpipe=false -Dpipewire=enabled \
	-Dpulse=disabled -Drecorder=false -Dshout=disabled -Dsnapcast=false \
	-Dsndio=disabled -Dsolaris_output=disabled \
	-Ddbus=disabled -Dexpat=disabled -Dicu=disabled -Diconv=disabled \
	-Dnlohmann_json=disabled -Dpcre=disabled -Dsqlite=enabled -Dzlib=enabled \
	-Dzeroconf=disabled -Dipv6=disabled

meson compile -C build
meson install -C build --no-rebuild

# ---------------------------------------------------------------------------
# Debloated runtime libraries (must be the last pacman transaction)
# ---------------------------------------------------------------------------
echo "Installing debloated packages..."
echo "---------------------------------------------------------------"
get-debloated-pkgs --add-common --prefer-nano

echo "Dependencies and sources are ready."
