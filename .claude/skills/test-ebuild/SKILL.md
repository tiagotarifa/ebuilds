---
name: test-ebuild
description: Build, install into the image directory and QA-check an ebuild of this overlay as a normal user (no root), for every relevant USE combination. Use after changing an ebuild, a patch or a Manifest, or when asked to test/validate a package.
---

# Test an ebuild without root

Root is not available: never use `sudo`, `su`, `doas` or a real `emerge`. Everything below
writes only to `.work/` inside the repository (git-ignored).

## 1. Prepare the environment

```sh
source .claude/skills/test-ebuild/scripts/portage-user-env.sh
```

It sets `PORTAGE_TMPDIR`, `DISTDIR` (pointing at `fontes/`; read-only except for Brave's source cache),
`PORTAGE_REPOSITORIES` and disables the root-only features. It must be sourced, not
executed (executing it fails on purpose). Source it in the same shell command as the
`ebuild` calls, since shell state does not persist between tool calls.

It also enables `FEATURES=ccache` (cache in the main checkout's `.work/ccache`, 50 GiB) with
`CCACHE_BASEDIR=$PORTAGE_TMPDIR`, so repeated builds and other USE combinations reuse the
objects. After changing `PORTAGE_TMPDIR` (Brave), also `export CCACHE_BASEDIR="$PORTAGE_TMPDIR"`.
Use `CCACHE_DISABLE=1` when a build must not come from the cache (e.g. to see every
compiler warning again: ccache replays them, but only for cached objects), and
`ccache -s` to see the hit rate.

`www-client/brave-browser` writes its source cache to `fontes/brave-browser-src/` (git-ignored).
To test the download path, move that tarball aside instead of deleting it (it takes long to
rebuild); to test the cached path, use a different `PORTAGE_TMPDIR` than the one that
created it, which catches absolute build paths left in the tree, and run `ebuild` under
`unshare -cn` (same user, no network) to prove it builds offline.

Brave needs a short `PORTAGE_TMPDIR` (set it after sourcing the script, e.g.
`/var/tmp/bt-a`, and re-export `CCACHE_BASEDIR`): under `.work/`, `tsx` (run by `pnpm run init`) creates its Unix socket
at `${T}/tsx-<uid>/<pid>.pipe`, which exceeds the 108-character limit, and `init` fails
with `listen EINVAL`.

If a distfile is missing from `fontes/`, stop and ask the user to download it with a
browser (Epson's CDN returns 403 to scripts); `pkg_nofetch` in the ebuild says from where.

## 2. Build and install into the image

For each USE combination that matters. The combinations of every package are listed in
`PACKAGES` in `tools/auto-update/auto-update.py` (e.g. epsonscan2: `-gui -wifi`, `gui`,
`wifi`); for a new package, cover at least the defaults, everything off and everything on,
and add it there.

```sh
cd <category>/<pkg>
USE="<flags>" CFLAGS="-O3 -march=native -pipe" CXXFLAGS="-O3 -march=native -pipe" \
	ebuild <pkg>-<ver>.ebuild clean install > "$EBUILD_TEST_DIR/<pkg>-<flags>.log" 2>&1
```

Do not run `ebuild … manifest` here: the fetch phase must verify the distfile against the
committed Manifest. A digest mismatch means the distfile in `fontes/` differs from the one
the Manifest was made from — report it instead of regenerating the Manifest. Only
`bump-epsonscan2` (a deliberate version or distfile change) regenerates Manifests.

Then inspect, stripping colour codes:

```sh
sed 's/\x1b\[[0-9;]*m//g' "$EBUILD_TEST_DIR/<pkg>-<flags>.log" | grep -A6 "QA Notice\| ERROR"
```

- Fix every QA notice that comes from the package. The only expected one is an unresolved
  soname for a dependency that isn't installed on the test machine (see step 4).
- Treat `-Wreturn-type`, `-Waggressive-loop-optimizations` and similar "severe warnings"
  as bugs: with `-O3` they cause real miscompilations. Patch them.
- Check the installed tree in `$PORTAGE_TMPDIR/portage/<category>/<pkg>-<ver>/image/`.
- Run `scanelf -n` on the installed binaries for each USE combination: a flag that is off
  must remove its library from NEEDED (otherwise the dependency is automagic and needs a
  patch or a configure switch), and libraries pulled in only by `pkg-config` output must
  disappear under the default `-Wl,--as-needed` (otherwise `LDFLAGS` end up after the
  libraries on the link line). For epsonscan2 also check `readelf -d` on the libraries
  (RUNPATH = `/usr/lib64/epsonscan2/`).

## 3. Check metadata and dependency resolution

```sh
pkgcheck scan <category>/<pkg>
```

Fix what it reports (missing USE defaults in dependencies, outdated `PYTHON_COMPAT`, …).

`emerge` always asks for permission (see `.claude/settings.json`); only ever run it with `-p`.

```sh
portageq metadata / ebuild <category>/<pkg>-<ver>::tiagotarifa IUSE RDEPEND PDEPEND
ACCEPT_KEYWORDS="~amd64" ACCEPT_LICENSE="*" USE="<flags>" emerge -pv <category>/<pkg>::tiagotarifa
```

## 4. Dependencies that aren't installed

If a build dependency is missing on the test machine, stop and ask the user to install it
with `emerge` (they have root; say which USE flags it needs, if any). Only if they prefer
not to, and they authorise it, build it from its upstream source into a prefix under
`.work/` and inject it **only for the test** (`CXXFLAGS="… -I<prefix>/include"`,
`LDFLAGS="… -L<prefix>/lib64"`). Never change the ebuild to point at it.

## 5. Runtime tests

The installed image has `/usr/...` paths compiled in, so it can't run from `image/`. To
exercise the SANE backend, configure the sources with CMake directly and
`-DCMAKE_INSTALL_PREFIX=$EBUILD_TEST_DIR/root`, install, then:

```sh
mkdir -p "$EBUILD_TEST_DIR/root/sane.d" "$EBUILD_TEST_DIR/root/lib64/sane"
echo epsonscan2 > "$EBUILD_TEST_DIR/root/sane.d/dll.conf"
ln -sf ../epsonscan2/libsane-epsonscan2.so "$EBUILD_TEST_DIR/root/lib64/sane/libsane-epsonscan2.so.1"
HOME="$EBUILD_TEST_DIR/home" SANE_CONFIG_DIR="$EBUILD_TEST_DIR/root/sane.d" \
	LD_LIBRARY_PATH="$EBUILD_TEST_DIR/root/lib64/sane" scanimage -L
```

Network scanning additionally needs the plugin's `non-free-exec/` copied into the prefix
and the hardcoded `/usr/libexec/epsonscan2-ocr` path (see CLAUDE.md) redirected in a
throw-away copy of the sources. Machine-specific test hardware is described in
`CLAUDE.local.md`, if present. Anything that needs the real `/usr` install (udev rules,
simple-scan) must be reported to the user as untested.

## 6. Report

Summarise per USE combination: build result, QA notices, what was tested at runtime and
what remains for the user to verify after installing as root.
