#!/bin/bash
# Launcher for www-client/brave-browser, adapted from www-client/chromium-common.
# The ebuild substitutes the values marked @...@.

BRAVE_HOME="@BRAVE_HOME@"
OZONE_AUTO_SESSION=@OZONE_AUTO_SESSION@

# System-wide flags: BRAVE_FLAGS in /etc/brave-browser/default (and any other
# file in that directory).
for f in /etc/brave-browser/*; do
	# Skip backup files and hidden files
	case "${f}" in
		*~|*.bak|*.old|*.swp|*.tmp|*/.*) continue ;;
	esac
	[[ -f "${f}" ]] && source "${f}"
done

# BRAVE_USER_FLAGS from the environment replaces the system default.
BRAVE_FLAGS=${BRAVE_USER_FLAGS:-"${BRAVE_FLAGS}"}

# Per-user flags, one or more per line; lines starting with # are comments.
user_conf=${XDG_CONFIG_HOME:-${HOME}/.config}/brave-flags.conf
if [[ -r ${user_conf} ]]; then
	BRAVE_FLAGS+=" $(sed -e 's/#.*//' "${user_conf}" | tr '\n' ' ')"
fi

if [[ ${EUID} == 0 && -O ${XDG_CONFIG_HOME:-${HOME}} ]]; then
	# Running as root with HOME owned by root.
	# Pass --user-data-dir to work around upstream failsafe.
	echo "Refusing to run as root is a safety feature. Running as root disables the sandbox." >&2
	BRAVE_FLAGS="--user-data-dir=${XDG_CONFIG_HOME:-${HOME}/.config}/BraveSoftware/@PROFILE_DIR@
		${BRAVE_FLAGS}"
fi

# Widevine (USE=widevine): Brave's own download of the CDM needs Brave's
# private services key and fails in this build. Point the profile at the CDM
# from www-plugins/chrome-binary-plugins through the hint file the component
# updater would otherwise write. An existing hint is left alone.
WIDEVINE_CDM="@WIDEVINE_CDM@"
if [[ ${WIDEVINE_CDM} == /* && -f ${WIDEVINE_CDM}/manifest.json ]]; then
	user_data_dir=${XDG_CONFIG_HOME:-${HOME}/.config}/BraveSoftware/@PROFILE_DIR@
	for arg in ${BRAVE_FLAGS} "$@"; do
		[[ ${arg} == --user-data-dir=* ]] && user_data_dir=${arg#--user-data-dir=}
	done
	hint=${user_data_dir}/WidevineCdm/latest-component-updated-widevine-cdm
	if [[ ! -e ${hint} ]]; then
		mkdir -p "${hint%/*}" 2>/dev/null &&
			printf '{"Path":"%s"}' "${WIDEVINE_CDM}" > "${hint}" 2>/dev/null
	fi
	unset arg hint user_data_dir
fi

# Select session type and platform when both X11 and Wayland are built in
if [[ ${OZONE_AUTO_SESSION} == true ]]; then
	if [[ ${XDG_SESSION_TYPE} == x11 ]]; then
		platform=x11
	elif [[ ${XDG_SESSION_TYPE} == wayland || -n ${WAYLAND_DISPLAY} ]]; then
		platform=wayland
	else
		platform=x11
	fi
	if ${DISABLE_OZONE_PLATFORM:-false}; then
		platform=x11
	fi
	BRAVE_FLAGS="--ozone-platform=${platform} ${BRAVE_FLAGS}"
fi

# Release channel, as in Brave's own packages (otherwise "unknown").
export CHROME_VERSION_EXTRA="stable"
export CHROME_WRAPPER="$(readlink -f "$0")"
export CHROME_DESKTOP="brave-browser.desktop"

# Sanitise std{in,out,err} because they'll be shared with untrusted child
# processes (http://crbug.com/376567).
exec < /dev/null
exec > >(exec cat)
exec 2> >(exec cat >&2)

exec -a /usr/bin/brave-browser "${BRAVE_HOME}/brave" ${BRAVE_FLAGS} "$@"
