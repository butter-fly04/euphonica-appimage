# Euphonica AppImage

Self-contained AppImages of [Euphonica](https://github.com/htkhiem/euphonica),
a GTK4/libadwaita MPD client.

Every upstream tag is published as **two compatible variants in the same
GitHub release**:

| Asset | Built with | Runs on |
|---|---|---|
| `Euphonica-*-fedora44-x86_64.AppImage` | Fedora 44 in rootless Podman | glibc 2.43+ (Fedora 44, Ubuntu 26.04, Linux Mint 27 or newer) |
| `Euphonica-*-anylinux-x86_64.AppImage` | Arch Linux + [quick-sharun](https://github.com/pkgforge-dev/Anylinux-AppImages) | Any Linux, including older glibc and musl distros (bundles its own glibc and dynamic loader) |

Both bundle the same application and the same minimal MPD server.  Pick the
Fedora build for a native glibc 2.43+ system, or the anylinux build when you
want maximum portability.

## Builds run on GitHub

No build is required on the host.  The workflow
[`.github/workflows/build.yml`](.github/workflows/build.yml) runs on GitHub
Actions:

- on every push to `main`,
- weekly on a schedule (skips tags that already have both variants), and
- on demand, where you can choose `all`, `anylinux`, or `fedora`.

The Fedora job builds and tests the AppImage inside rootless Podman.  The
anylinux job builds in the Arch Linux container, deploys the binaries with
`quick-sharun`, and smoke-tests the result.  The anylinux AppImage is then
tested on Debian 12, Ubuntu 24.04, Fedora 44 and Arch Linux.  Debian 11 is
replaced by Debian 12, and Alpine/musl testing is intentionally skipped; the
bundle itself still supports musl hosts.

A single `release` job downloads both artifacts and uploads them to the release
tagged with the upstream tag, so the two variants always live under the same
release.

### Manual run

```sh
gh workflow run build.yml --ref main -f variant=all
gh workflow run build.yml --ref main -f variant=anylinux -f force=true
```

Or use **Actions → Build Euphonica AppImages → Run workflow**.

## Local builds

### Fedora 44 (native glibc)

```sh
./build.sh fedora44
```

See [BUILD-PROCESS.md](BUILD-PROCESS.md) for the complete Fedora recipe,
including the minimal MPD build and the path-relocation strategy.

### anylinux

The anylinux build needs an Arch Linux environment with
[`quick-sharun`](https://github.com/pkgforge-dev/Anylinux-AppImages/blob/main/useful-tools/quick-sharun.sh)
and `get-debloated-pkgs` installed:

```sh
export EUPHONICA_TAG=v0.99.8-beta-1
/bin/sh anylinux/get-dependencies.sh
/bin/sh anylinux/make-appimage.sh
```

The scripts install the dependencies, build Euphonica and a minimal MPD, then
deploy them with `quick-sharun`.  The result is written to
`dist/Euphonica-*-anylinux-x86_64.AppImage`.

## What is bundled

- Euphonica itself (Rust, release build with LTO and stripped symbols)
- GTK 4, libadwaita, GLib/GIO, Pango, Cairo and the rest of the ELF closure
- PipeWire client libraries, client configuration and SPA plugins
- libsecret, OpenSSL, SQLite, libwebp, ALSA
- A **minimal MPD 0.24.15** built from source:
  - decoders: FLAC, Vorbis, Opus, MP3
  - tag reader: libid3tag
  - resampler: SoXr
  - outputs: PipeWire, ALSA, FIFO (for the spectrum analyser)
  - storage: SQLite stickers and zlib-compressed database
  - everything else (FFmpeg, fluidsynth, MIDI, HTTP/WebDAV, UPnP, D-Bus,
    systemd, ...) is disabled
- GSettings schemas, the Adwaita icon theme, Euphonica's flags and translations

The Fedora build links against the host glibc (as usual for AppImages).  The
anylinux build also bundles glibc and the dynamic loader, which is what lets it
run on non-FHS and musl systems.

## How the relocated paths work

Euphonica has two compile-time paths:

- `PKGDATADIR` (GResource and flag SVGs)
- `LOCALEDIR` (translations)

Both builds change these to fixed `/tmp` paths before Rust compiles:

- Fedora: `/tmp/.euphonica-data` and `/tmp/.euph-locale`, pointed at the mount
  by `packaging/AppRun`.
- anylinux: the same paths, pointed at the mount by
  `anylinux/euphonica-paths.hook`, which is sourced by the sharun `AppRun`.

Doing the relocation before compiling avoids patching a linked Rust binary,
where string literals may be partly folded into immediates.  The symlink helper
refuses to overwrite another user's links.

`AppRun` prepends the bundle to `PATH`, so Euphonica's Standalone Mode finds the
bundled `mpd`.  Client mode works without MPD.
