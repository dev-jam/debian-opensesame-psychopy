# PsychoPy and OpenSesame Debian packages for trixie

The packaging of PsychoPy, OpenSesame, Sigmund Analyst and their Python
dependencies for Debian 13 (trixie), as published in the
[dev-jam apt repository](https://dev-jam.github.io/debian/) (component
`experimentation`). These are local builds by Bob Rosbag, not official
Debian packages.

This repository is generated from a private working tree with
`scripts/export-public.sh`; changes are made there and exported here.

## Contents

| Path | What |
| --- | --- |
| `<source>-debian/` | the `debian/` directory of one source package; unpack the upstream tarball and copy this directory into it as `debian/` |
| `scripts/build-src.sh` | builds one source package with sbuild for trixie and runs lintian |
| `scripts/wheel2deb.sh`, `scripts/build-wheels.sh` | repackage upstream wheels (compiled modules not in Debian, such as tree-sitter, ruff, fastnumbers, psychtoolbox, ffpyplayer) as .debs; `build-wheels.sh` holds the table of versions and options |
| `scripts/chroot-tests/` | install tests in a clean trixie chroot (mmdebstrap, unshare mode, no root) |
| `scripts/step5/` | a test experiment for the PsychoPy backend |
| `scripts/check-pydeps` | checks a Python dependency closure against apt |

Source packages and their versions:

| Source package | Version |
| --- | --- |
| `datamatrix` | 1.0.20-0+devjam1 |
| `detect-indent` | 1.0.0-0+devjam1 |
| `opensesame-core` | 4.1.25-0+devjam2 |
| `opensesame-extension-osweb` | 2.2.9.4-0+devjam1 |
| `opensesame-extension-sigmund` | 1.4.2-0+devjam1 |
| `opensesame-plugin-media-player-mpy` | 0.2.3-0+devjam3 |
| `opensesame-plugin-psychopy` | 0.8.0-0+devjam1 |
| `psychopy` | 2027.1.0~git20261126.958ba8f-0+devjam2 |
| `pyalsaaudio` | 0.11.0-2+devjam1 |
| `pyqt-code-editor` | 1.2.0-0+devjam1 |
| `python-fileinspector` | 1.0.2-0+devjam1 |
| `python-mediadecoder` | 0.2.3-0+devjam1 |
| `python-pseudorandom` | 0.3.2-0+devjam1 |
| `python-qnotifications` | 2.0.6-0+devjam1 |
| `qdatamatrix` | 0.1.35-0+devjam1 |

## Building a source package

Requirements: Debian trixie with sbuild in unshare mode (`$chroot_mode =
'unshare'` in `~/.config/sbuild/config.pl`), lintian, devscripts.

1. Get the upstream tarball as `<source>_<version>.orig.tar.<ext>`: with
   `uscan --download-current-version` and the `watch` file, or for
   opensesame-core with `opensesame-core-debian/get-orig-source`, which
   makes it with `git archive` from one setting, `UPSTREAM_REF`
   (`release/X.Y.Z` from open-cogsci/OpenSesame by default, `staging` for
   the dev-jam fork).
2. Build:

   ```bash
   scripts/build-src.sh <source> <upstream-version> <orig tarball> <source>-debian
   ```

   The results go to `build/<source>/`. Some test suites need local debs
   of this repository as build-dependencies; pass them with
   `EXTRA_DEBS="a.deb b.deb"` (they are marked `<!nocheck>`).

Versions: packages not in Debian are `<upstream>-0+devjamN`; a published
version is never rebuilt with other contents, a change gets the next
revision.

## Licence

Each `debian/` directory carries its own `copyright` file. The scripts are
licensed under the GNU General Public License version 3 or later; see
`COPYING`.
