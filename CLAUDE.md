# CLAUDE.md

Gentoo overlay (repo name `tiagotarifa`) for Epson Scan 2, Brave, AppleWin, Shotcut, Ironwail,
BlastEm and OpenBOR. Public repository: see [Privacy](#privacy) before committing anything.

## Layout

- `media-gfx/epsonscan2/` — Epson Scan 2 built from source (CMake). Patches in `files/`,
  applied in the order of the `PATCHES` array.
- `media-gfx/epsonscan2-non-free-plugin/` — Epson's binary plugin, unpacked from the RPM
  bundle with `rpm.eclass`.
- `www-client/brave-browser/` — Brave built from source (brave-core + Chromium). `files/` has
  the launcher, `/etc/brave-browser/default`, the support-file generator and patches.
- `games-emulation/applewin/` — AppleWin (Apple II emulator), CMake, snapshot of
  audetto/AppleWin `master`; git submodules (imgui, imgui_club, imgui-filebrowser, QHexView)
  are separate `SRC_URI` tarballs pinned to the commits the snapshot references.
- `media-video/shotcut/` — Shotcut, a version bump of the Gentoo ebuild (same name, higher
  version than `::gentoo`). Compare with the Gentoo ebuild and with upstream's
  `CMakeLists.txt` on every bump; drop the package once Gentoo catches up.
- `games-fps/ironwail/` — Ironwail (Quake engine), CMake, from GitHub release tags.
- `games-emulation/blastem/` — BlastEm (Genesis emulator), plain Makefile, from the `vX.Y.Z`
  tags of upstream's Mercurial repository (hgweb `archive/` tarball).
- `games-engines/openbor/` — OpenBOR (2D beat 'em up engine), plain Makefile in `engine/`,
  from GitHub release tags `v<build>`; PV is upstream's `<major>.<minor>.<build>` (4.0.7533).
- `metadata/layout.conf` — `thin-manifests = true`: Manifests only hold `DIST` lines.
- Each package has a `README.md` for end users; the root `README.md` links to them.
- `fontes/` (git-ignored) holds the distfiles; they can't be committed or redistributed.
  Never upload distfiles or sources that are already downloadable elsewhere (GitHub
  releases included).

## Ebuild conventions

- EAPI 8, `KEYWORDS="~amd64"` (plugin: `-* ~amd64`).
- Never change a committed ebuild in place: copy it to the next revision (`foo-1.0.ebuild` →
  `foo-1.0-r1.ebuild`, `-r1` → `-r2`; see the
  [devmanual](https://devmanual.gentoo.org/eclass-reference/ebuild/index.html)) and edit the
  copy. Keep only the three most recent ebuilds of each package; delete older ones, plus
  patches in `files/` that only they use. Patches are named after `${P}`, which has no
  revision, so revisions share them.
- Both Epson distfiles are `RESTRICT="fetch"`: Epson's CDN rejects automated downloads (HTTP 403),
  so `pkg_nofetch` explains the manual download.
- Patch files are named `${P}-<topic>.patch` and start with a short paragraph explaining
  why. Generate them with `git diff` from a scratch git tree of the sources (see the
  `bump-epsonscan2` skill), never by hand.
- epsonscan2 USE flags: `gui` (Qt6 front-end; off → SANE driver only, no Qt) and `wifi` (default off;
  `PDEPEND` on the proprietary plugin plus `net-dns/avahi[dbus]`). Without `wifi` everything
  installed must stay free software.
- Every build must respect the user's `CFLAGS`/`LDFLAGS` and work with
  `-O3 -march=native -pipe`; never re-add hardcoded `-O`/`-std` flags (e.g. BlastEm's
  `-O2 -flto`). Brave follows `www-client/chromium` instead: user flags are filtered unless
  `USE=custom-cflags`.

## Upstream facts that are easy to miss

- `EPSON_INSTALL_PATH` (`/usr/$(get_libdir)/epsonscan2/`) is compiled in; the SANE backend
  `dlopen`s `libepsonscan2.so` from there, and plugins are looked up in `non-free-exec/`.
- `-DEPSON_OCR_INSTALL_PATH=` is mandatory or `SearchablePDFPlugin.cpp` fails to build.
- For network devices `Engine.cpp` (`FindConnectionType`) only proceeds if
  `/usr/libexec/epsonscan2-ocr/ocr-engine-getrotate` (shipped by the plugin) exists.
- Network discovery runs `avahi-browse -r -p -t _scanner._tcp` (`NetFinder.cpp`); manual IPs
  are read from `~/.epsonscan2/Network/epsonscan2.conf` (`[Network]`, one IP per line).
- Debug logging (`CommonUtility/DbgLog.cpp`) is enabled only when `/tmp/epson` exists.
- The prebuilt `es2netif` always appends to `/tmp/test.txt` and segfaults when `fopen`
  fails (file owned by another user, `fs.protected_regular`); the plugin's `tmpfiles.d`
  entry creates it 0666 as root.
- `/tmp/epsonWork/interrupt.dat` is the `ftok` key of the IPC between `es2netif` and
  `ipcInterfaceImpl.cpp`: keep that path. Temporary images no longer go there: the
  `per-user-workdir` patch makes `ES_GetWorkTempPath()` return a `mkdtemp()` folder.
- Upstream sources use CRLF line endings in many files; patches keep them, so edit them with
  tools that preserve `\r`.
- SANE's dll backend needs `/usr/lib*/sane/libsane-epsonscan2.so.1` symlinks (`dosym`).

## Brave facts that are easy to miss

- No source tarball exists: `src_unpack` runs brave-core's `pnpm run init --no-history`
  (gclient). `PROPERTIES="live"` is what gives `src_unpack` network access under
  `network-sandbox` (Portage `doebuild.py`, `_doebuild_spawn`); every later phase must work
  offline. Only the pinned Node 26 tarball is in `SRC_URI`.
- The prepared tree (`src/` without VCS data, `pnpm/`, `pnpm-store/`) is cached in
  `${PORTAGE_ACTUAL_DISTDIR}/brave-browser-src/${P}-src.tar.zst` (the phases' `DISTDIR`
  is a shadow dir; `addwrite` as in `git-r3`); when present `src_unpack` only extracts it.
  Never add it to `SRC_URI`/Manifest nor upload it. Anything `src_unpack` adds that later
  phases need must live under `WORKDIR` and go into the tarball (`brave_node_env`).
- brave-core's `devEngines` demand Node 26 (≥ 26.13.1) and pnpm ≥ 11.28.11 (hard failure otherwise); both
  are pinned at the top of the ebuild (`NODE_VER`, `PNPM_VER`), with `CHROMIUM_VER` checked
  against `brave/package.json`.
- gclient runs `git reset --force` on the repository it finds at `src/`: keep
  `GIT_CEILING_DIRECTORIES` set, or it climbs into an enclosing checkout (it once picked up
  this overlay from `.work/`).
- Brave patches `chrome/VERSION` to `156.<brave version>`; the Chromium version lives in
  `brave/package.json` (`config.projects.chrome.tag`). `init` writes it before `src_prepare`
  creates `.env`, and outside CI/release builds it zeroes the patch number, hence the
  `ignore_patch_version_number=false` `.env` in `src_unpack`.
- The channel comes from `CHROME_VERSION_EXTRA` (the launcher exports `stable`; unset means
  "unknown"). Non-official builds append `-Development` to the profile directory.
- Before `gn gen`, `pnpm run build` copies Brave's branding over Chromium's; the ebuild runs
  `build.ts Release --prepare_only` for that, configured by `brave/.env`
  (`is_brave_release_build=1` selects the release logos, `is_brave_origin_branded`).
- GN args mirror `brave/build/commands/lib/buildArgs.ts`. Official builds assert that
  `brave_services_key`, `service_key_search`, `service_key_stt` and `service_key_aichat` are
  non-empty; they are private, so the ebuild uses `BRAVE_*` env vars or a placeholder.
- Not optional despite having buildflags (referenced unconditionally): commander, containers,
  custom NTP background, local AI, Request-OTR, Widevine (`brave.widevine_opted_in` is read
  unguarded: `-widevine` builds crash at startup). VPN is Windows/Mac/Android only.
  `system-icu` breaks (`icudata`/`copy_icudata` missing from the unbundle shim).
- `brave/vendor/web-discovery-project/.git/HEAD` is a build input; keep it when deleting VCS
  data.
- Hidden network use during the build (masked by caches in a normal `$HOME`): wasm-pack's
  `cargo metadata` (private `CARGO_HOME` with `offline` + vendored crates) and pnpm's
  `packageManager` switch in web-discovery-project (`pnpm_config_pm_on_fail=ignore`).
  pnpm 11's `verifyDepsBeforeRun` also reinstalls before `pnpm run build-module` (it
  recreates `node_modules`, e.g. "Unexpected store location"); with a TTY on stdin (emerge
  run from a terminal) it hangs on a "Proceed?" prompt. Hence
  `pnpm_config_verify_deps_before_run=false`, `pnpm_config_offline=true` and `ninja </dev/null`.
  `test-ebuild` (no network sandbox, no TTY) can't catch this.
- Cargo builds C/C++ for Brave's wasm tools with `$CC`/`$CXX`: GCC at `-O3` breaks binaryen,
  so the ebuild always exports upstream's clang. The unbundle toolchain appends `$CFLAGS`
  after a target's own flags, so a user `-march` would override Skia's per-file
  `-march=x86-64-v4`: with `custom-cflags`, `files/redirect-cc.py` (the GN `cc_wrapper`)
  puts `-march`/`-mtune`/`-mcpu` right after the compiler instead.
- The compilers are called by absolute path, so Portage's ccache masquerade in `PATH` has no
  effect: with `FEATURES=ccache`, `redirect-cc.py --launcher=ccache` runs them through ccache.
- A system LLVM/Rust toolchain fails at `gn gen` (Chromium 156 builds Rust std and crubit
  bindings itself); there is no `system-toolchain` flag.
- Telemetry is blocked by `${P}-disable-telemetry.patch`, which makes Brave Origin's
  "telemetry off" branches (`IS_BRAVE_ORIGIN_BRANDED`) unconditional and hard-codes the
  gates (`P3AService::IsP3AEnabled()`, the referral/SERP usage-ping checks, crash upload
  URL); there is no `stats` flag. `${P}-unofficial-build-notice.patch` adds the
  "Unofficial build" line to `brave://settings/help`. Rebase both on every bump.
- Brave's servers check the `BraveServiceKey` header (`BRAVE_SERVICES_KEY`): without it
  `go-updater.brave.com` (components, Widevine) and `translate.brave.com` answer 403; Chrome
  Web Store extensions come from Google and work. `${P}-disable-translate.patch` (applied only
  without `BRAVE_SERVICES_KEY`) makes `BraveHasAPIKeyConfigured()`, used only by
  `TranslateManager`, return false, which hides the translator. `USE=widevine` makes the
  launcher write `<profile>/WidevineCdm/latest-component-updated-widevine-cdm` pointing at
  `chrome-binary-plugins`' CDM (`GetHintedWidevine()` in `cdm_registration.cc`).
- Re-running later phases of an existing build dir reuses `temp/environment`: delete it (and
  `.setuped`) for ebuild edits to take effect.

## AppleWin facts that are easy to miss

- The source is audetto/AppleWin, not the seanshpark/AppleWinLinux fork (a Raspberry Pi 1
  hack: hardcoded `-march=armv6`, CPU forced to 65C02).
- With every `BUILD_*` frontend option OFF upstream builds all of them, hence the
  `REQUIRED_USE`.
- `ROOT_PATH` (resources relative to the executable, i.e. `g_sProgramDir` with the debugger
  `.SYM` files) is compiled in; the `resource-path` patch sets it to `../share/applewin`.
  It's only used by `common2` (every frontend but `qapple`), as is `testyaml`.
- `resource/Cousine-Regular.ttf` is a symlink into the imgui submodule and is embedded by
  every frontend, so the imgui tarball is needed even with `-sdl`.
- `--log` always writes `/tmp/AppleWin.log` (`Log.cpp`).

## Ironwail and BlastEm facts that are easy to miss

- Ironwail's codecs are automagic upstream (`pkg_check_modules` with no option); the
  `codec-options` patch adds `USE_CODEC_<NAME>` options. `ironwail.pak` is only searched next
  to the executable and in the Quake basedirs, hence the `datadir` patch
  (`IRONWAIL_DATADIR`). Of the store installs, only Steam is detected on Linux.
- BlastEm's Makefile assigns `CFLAGS`/`LDFLAGS` with `:=` and forces `-O2 -flto` through
  `OPT`: the `flags` patch adds `EXTRA_CFLAGS`/`EXTRA_LDFLAGS` and the ebuild passes `OPT=`.
  `NO_FILE_CHOOSER` is broken upstream (`filechooser_nulll.o`) and `NOGL` doesn't build.
- BlastEm's `DATA_PATH` is compiled in; `bundled_file_path()` also uses it for `termhelper`
  (debugger), hence the symlink from `/usr/share/blastem` to `/usr/libexec/blastem`. Relative
  Sega CD/ColecoVision BIOS paths resolve there too, so users must configure absolute ones.
- `menu.bin`/`tmss.md` need the `vasm` assembler (not in Gentoo) and are not built.
- BlastEm's GTK file chooser is `dlopen()`ed; `pkg-config gtk+-3.0` at build time is what
  enables it (automagic upstream, controlled by `USE=gtk` through `GTKFLAGS`/`CHOOSER`).

## OpenBOR facts that are easy to miss

- `version.sh` asks for the build number interactively outside a git checkout, so the ebuild
  writes `version.h` itself.
- The Makefile appends to `CFLAGS` (`+=`): pass them through the environment, never on the
  `make` command line. `CC`, `INCLUDES` and `LIBRARIES` default to cross-SDK paths
  (`/gcc`, `-I/include`, an rpath) and must be overridden; `NO_STRIP=1` avoids stripping.
- `-std=gnu99` stays: the code has pre-C23 unprototyped declarations (`f()` called with
  arguments) that GCC's default C23 rejects.
- `Paks/`, `Saves/`, `Logs/` and `ScreenShots/` are relative to the current directory, hence
  the `files/openbor` launcher (cd to `${XDG_DATA_HOME:-~/.local/share}/openbor`, binary in
  `/usr/libexec/openbor`). All resources are embedded in the binary.

## Testing

Use the `test-ebuild` skill: it runs `ebuild … clean install` as a normal user with a
private `PORTAGE_TMPDIR` under `.work/` (git-ignored) and `DISTDIR=fontes/`. Test every USE
combination, check QA notices, `scanelf -n` (no automagic dependencies) and
`pkgcheck scan`. Never use `sudo`/`su`/root and never run a real
`emerge` (only `emerge -p`, which asks for permission); installing is left to the user.
Brave's `pnpm run init` fails with a `PORTAGE_TMPDIR` under `.work/`: `tsx` creates a Unix
socket in `${T}` and the path exceeds 108 characters. Use a short one such as
`/var/tmp/bt-a` for that test.
The environment script enables `FEATURES=ccache` with `CCACHE_DIR=.work/ccache` (of the main
checkout, shared by the auto-update worktrees) and `CCACHE_BASEDIR=$PORTAGE_TMPDIR`, so
builds in different build directories share hits: re-export `CCACHE_BASEDIR` when changing
`PORTAGE_TMPDIR`, and use `CCACHE_DISABLE=1` for a build that must not use the cache.

## Automation

`tools/auto-update/auto-update.py` (run weekly from cron by `cron.sh`) checks upstream for new
releases: GitHub for Brave, Shotcut, Ironwail, OpenBOR and AppleWin (release tags only, not `master`),
BlastEm's hgweb `raw-tags`, the AUR as a proxy for Epson (its site rejects scripts; Epson bumps
start once the user puts the distfiles in `fontes/`). For each package with a new release it
works in a git worktree (`.work/auto-update/wt/`) on a branch `auto-update/<pn>-<version>`.
There it copies the newest ebuild and patches mechanically, regenerates the Manifest and runs
the `test-ebuild` procedure. If that passes it keeps three ebuilds, updates the READMEs, checks
the diff for private data and commits on the branch. It never touches `main` and never pushes.
Only when something fails does it start `claude -p` with `fix-prompt.md`: Claude fixes the
worktree and re-tests with `--resume <pkg>`, and the script commits. Claude never commits. Logs
and `report.md` are in `.work/auto-update/logs/`. A branch that exists blocks that version
until it is merged or deleted, except one with no commit whose state is missing or still
`preparing`: that is an interrupted run (Ctrl+C, kill), and the next run recreates it. Run by
hand from a terminal, `cron.sh` also shows the output (otherwise it only goes to the log).
`AUTO_UPDATE_SCRATCH` (set in the crontab line) moves the build directories, Brave's
`PORTAGE_TMPDIR` included, to another disk; `cron.sh` runs everything under `ionice -c 3`. Publishing is `publish.sh`, which `cron.sh --publish` runs after a
successful run, inside the same lock: it cherry-picks the branches whose state is `committed`
onto `origin/main`, pushes, deletes the published branches and states and fast-forwards the
local `main`; a branch that doesn't apply is left for review.

## Privacy

This repository is published. Never commit data about the maintainer's machine, network or
employer:
- local paths;
- hostnames, IP addresses or the test scanner's model;
- local user names;
- personal or work e-mail addresses.

Use generic examples such as `192.168.0.10`. The following public identities are allowed:
- the maintainer's address in `metadata.xml` and the git author;
- the authors credited in upstream/third-party patches;
- the `Co-Authored-By` trailer. Machine-specific notes go in
`CLAUDE.local.md` (git-ignored). Commits use the repository's local `user.email`; check it
with `git config --local user.email` before committing.

## Skills

- `test-ebuild` — build and QA-check an ebuild without root.
- `bump-epsonscan2` — update to a new Epson Scan 2 release and rebase the patches.
