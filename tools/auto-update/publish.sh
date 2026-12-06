#!/bin/bash
# Publish the tested bumps: cherry-pick the commits of every auto-update/* branch whose state
# is "committed" onto origin/main, push, then drop the published branches, worktrees and
# states and fast-forward the local main. A branch that does not apply cleanly is left for
# review. Called by `cron.sh --publish`, inside its lock.
#
#   publish.sh             publish
#   publish.sh --dry-run   only show what would be pushed

set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
repo=$(git -C "${here}" rev-parse --path-format=absolute --git-common-dir) || exit 1
repo=${repo%/.git}
work=${repo}/.work/auto-update

dry_run=0
[[ ${1:-} == --dry-run ]] && dry_run=1

summary=()
msg() { echo "[$(date +%H:%M:%S)] $*"; }
notify() { # notify <title>
	msg "$1"; printf '%s\n' "${summary[@]}"
	if command -v notify-send >/dev/null && [[ -n ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
		notify-send -a "ebuilds publish" "$1" "$(printf '%s\n' "${summary[@]}" | head -c 900)"
	fi
	return 0
}
die() { summary+=("$1"); notify "Overlay publish: FAILED"; exit 1; }
git() { command git -C "${repo}" "$@"; }

bumps=() # "state|branch|worktree|cp|version"
for st in "${work}"/state/*.json; do
	[[ -e ${st} ]] || continue
	IFS='|' read -r status branch wt cp ver < <(jq -r \
		'[.status, .branch // "", .worktree // "", .cp, .version] | join("|")' "${st}")
	[[ ${status} == committed && -n ${branch} ]] || continue
	if ! git rev-parse -q --verify "refs/heads/${branch}" >/dev/null; then
		msg "${cp} ${ver}: branch ${branch} is gone, ignored"
		continue
	fi
	bumps+=("${st}|${branch}|${wt}|${cp}|${ver}")
done

if (( ! ${#bumps[@]} )); then
	msg "nothing to publish"
	exit 0
fi

git fetch -q origin || die "git fetch failed"

tmp=${AUTO_UPDATE_SCRATCH:-${work}}/publish-$$
git worktree add -q --detach "${tmp}" origin/main || die "git worktree add failed"
trap 'command git -C "${repo}" worktree remove --force "${tmp}" 2>/dev/null' EXIT

published=()
for b in "${bumps[@]}"; do
	IFS='|' read -r st branch wt cp ver <<<"${b}"
	base=$(command git -C "${tmp}" merge-base HEAD "${branch}")
	commits=$(command git -C "${tmp}" rev-list --reverse --no-merges "${base}..${branch}")
	if [[ -z ${commits} ]]; then
		msg "${cp} ${ver}: nothing to apply"
		continue
	fi
	msg "${cp} ${ver}: applying ${branch}"
	command git -C "${tmp}" log --oneline "${base}..${branch}"
	# shellcheck disable=SC2086
	if command git -C "${tmp}" cherry-pick ${commits}; then
		published+=("${b}")
	else
		command git -C "${tmp}" cherry-pick --abort
		summary+=("${cp} ${ver}: ${branch} does not apply, left for review")
	fi
done

if (( ! ${#published[@]} )); then
	summary+=("nothing published")
	notify "Overlay publish: nothing published"
	exit 0
fi

if (( dry_run )); then
	msg "dry run: would push"
	command git -C "${tmp}" log --oneline origin/main..HEAD
	exit 0
fi

command git -C "${tmp}" push -q origin HEAD:main || die "git push failed"
git fetch -q origin
for b in "${published[@]}"; do
	IFS='|' read -r st branch wt cp ver <<<"${b}"
	[[ -n ${wt} && -d ${wt} ]] && git worktree remove --force "${wt}"
	git branch -D "${branch}"
	rm -f "${st}"
	summary+=("published: ${cp} ${ver}")
	case ${cp} in
	games-emulation/applewin) summary+=("  review AppleWin's README (it describes a master snapshot)") ;;
	media-video/shotcut) summary+=("  compare Shotcut with the ::gentoo ebuild and CMakeLists.txt") ;;
	esac
done
if [[ $(git symbolic-ref -q --short HEAD) == main ]]; then
	git merge -q --ff-only origin/main || summary+=("local main did not advance (local changes?): run git pull")
else
	summary+=("the checkout is not on main; local main not updated")
fi
notify "Overlay publish: OK"
exit 0
