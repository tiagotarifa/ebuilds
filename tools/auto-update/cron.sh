#!/bin/bash
# Cron entry point of auto-update.py: one run at a time, sane environment, log file.
# With --publish, a successful run is followed by publish.sh (push of the tested bumps to
# main), still inside the lock: whatever waits for the lock sees the published overlay.
#
#   crontab: 30 21 * * 6  [AUTO_UPDATE_SCRATCH=<big disk dir>] <overlay checkout>/tools/auto-update/cron.sh --publish

set -u

publish=0
args=()
for a in "$@"; do
	if [[ ${a} == --publish ]]; then publish=1; else args+=("${a}"); fi
done
# Nothing to publish from a run that only checks or does not commit
[[ " ${args[*]} " == *" --check-only "* || " ${args[*]} " == *" --dry-run "* ]] && publish=0

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
repo=$(git -C "${here}" rev-parse --path-format=absolute --git-common-dir) || exit 1
repo=${repo%/.git}
work=${repo}/.work/auto-update
mkdir -p "${work}/logs" || exit 1

export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/bin"
export LANG=${LANG:-C.UTF-8}
# notify-send needs the user's session bus
if [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} && -S /run/user/${UID}/bus ]]; then
	export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/${UID}/bus
fi

exec 9>"${work}/lock"
if ! flock -n 9; then
	echo "another auto-update run is still going" >&2
	exit 0
fi

log=${work}/logs/cron-$(date +%Y%m%d-%H%M%S).log
cd "${repo}" || exit 1
# From a terminal, show the output too: a Brave build is silent for hours and looks stuck
if [[ -t 1 ]]; then
	echo "log: ${log}"
	[[ -z ${AUTO_UPDATE_SCRATCH:-} ]] && echo "warning: AUTO_UPDATE_SCRATCH is not set;" \
		"builds go to ${work}/build and Brave's to /var/tmp/bt-au (the crontab sets it)"
	output() { tee -a "${log}"; }
else
	output() { cat >>"${log}"; }
fi
ionice -c 3 nice -n 10 "${here}/auto-update.py" "${args[@]}" 2>&1 | output
status=${PIPESTATUS[0]}
if (( publish && status == 0 )); then
	"${here}/publish.sh" 2>&1 | output
	status=${PIPESTATUS[0]}
fi
# Keep the logs of the last ~3 months
find "${work}/logs" -mindepth 1 -maxdepth 1 -mtime +90 -exec rm -rf {} + 2>/dev/null
exit ${status}
