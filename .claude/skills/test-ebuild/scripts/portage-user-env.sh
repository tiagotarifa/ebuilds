# Source this file (do not execute it) to run Portage's `ebuild` command as a normal
# user against this overlay, without touching the system's PORTAGE_TMPDIR or repos.conf:
#
#   source .claude/skills/test-ebuild/scripts/portage-user-env.sh
#
# EBUILD_TEST_DIR overrides the work directory (default: <repo>/.work).
# FEATURES=ccache is on; the cache is <main checkout>/.work/ccache unless CCACHE_DIR is set.
# Distfiles are read directly from <repo>/fontes, the main checkout's also in a git worktree
# (Portage only reads them; the Brave ebuild writes its source cache to
# fontes/brave-browser-src).

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
	echo "error: source this file instead of executing it" >&2
	exit 1
fi

_portage_user_env() {
	local repo main gentoo
	repo=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel) || return 1
	# In a git worktree fontes/ is only in the main checkout
	main=$(git -C "${repo}" rev-parse --path-format=absolute --git-common-dir) || return 1
	main=${main%/.git}
	gentoo=$(portageq get_repo_path / gentoo) || return 1

	if [[ ! -d ${main}/fontes ]]; then
		echo "error: ${main}/fontes (distfiles) not found" >&2
		return 1
	fi

	export EBUILD_TEST_DIR=${EBUILD_TEST_DIR:-${repo}/.work}
	mkdir -p "${EBUILD_TEST_DIR}"/tmp || return 1

	export PORTAGE_TMPDIR=${EBUILD_TEST_DIR}/tmp
	export DISTDIR=${main}/fontes
	export PORTAGE_REPOSITORIES="
[DEFAULT]
main-repo = gentoo
[gentoo]
location = ${gentoo}
[tiagotarifa]
location = ${repo}
"
	# The sandboxes and privilege dropping need root; distlocks would write into DISTDIR.
	export FEATURES="-userpriv -usersandbox -sandbox -ipc-sandbox -network-sandbox -pid-sandbox -mount-sandbox -userfetch -distlocks ccache"
	# One compiler cache for every test, in the main checkout (shared by worktrees).
	# CCACHE_BASEDIR makes hits independent of the build directory: re-export it
	# when changing PORTAGE_TMPDIR. CCACHE_DISABLE=1 bypasses the cache.
	export CCACHE_DIR=${CCACHE_DIR:-${main}/.work/ccache}
	export CCACHE_BASEDIR=${PORTAGE_TMPDIR}
	mkdir -p "${CCACHE_DIR}" || return 1
	if [[ ! -e ${CCACHE_DIR}/ccache.conf ]]; then
		echo "max_size = 50G" > "${CCACHE_DIR}/ccache.conf" || return 1
	fi
	export PORTAGE_USERNAME=$(id -un) PORTAGE_GRPNAME=$(id -gn)
	# dobin, doins, ... run install -o/-g with these (default root)
	export PORTAGE_INST_UID=$(id -u) PORTAGE_INST_GID=$(id -g)

	echo "Portage user environment ready: ${EBUILD_TEST_DIR}"
}

if _portage_user_env; then
	unset -f _portage_user_env
	return 0
fi
unset -f _portage_user_env
return 1
