#!/bin/bash
# Test the one-time switch to power-profiles-daemon in pentoo-desktop's
# pkg_postinst, and in pentoo-core's the runlevel cleanup and the one-time
# switch from acpid to elogind for the power button: runs both functions
# on a fake root with stubs for the package manager's helpers.  Needs no root
# and no container.  From the repository root:
#
#   scripts/qa/test-power-profiles-switch.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail=0
n=0

# The functions of the only ebuild of a package, without its global scope.
functions_of() {
	local ebuilds=("${src}/pentoo/$1/$1"-*.ebuild)
	if [[ ${#ebuilds[@]} -ne 1 ]]; then
		echo "FAIL: expected exactly one $1 ebuild, found ${#ebuilds[@]}" >&2
		exit 1
	fi
	sed -n '/^[a-z_]*() {$/,/^}$/p' "${ebuilds[0]}"
}
desktop=$(functions_of pentoo-desktop) || exit 1
core=$(functions_of pentoo-core) || exit 1

# shellcheck disable=SC2034,SC2329 # used by the ebuild functions
postinst() (
	set -eu
	EROOT=${root} ROOT=${root}
	ewarn() { echo "ewarn $*"; }
	elog() { echo "elog $*"; }
	die() { echo "die"; exit 1; }
	use() { [[ " ${USE} " == *" $1 "* ]]; }
	has_version() { [[ $1 == "<pentoo/pentoo-desktop-2026.3-r1" && ${OLD_DESKTOP:-} == 1 ]]; }
	ver_test() { [[ $1 != "$3" && $(printf '%s\n' "$1" "$3" | sort -V | head -n1) == "$1" ]]; }
	eval "$1"
	pkg_postinst
)

# new_root SERVICE...: a root with power-profiles-daemon and elogind installed
# and the services enabled in the default runlevel
new_root() {
	n=$((n + 1))
	root=${tmp}/${n}
	mkdir -p "${root}"/etc/{init.d,acpi,runlevels/{boot,default}}
	touch "${root}"/etc/init.d/{power-profiles-daemon,elogind}
	local s
	for s in "$@"; do
		ln -s "/etc/init.d/${s}" "${root}/etc/runlevels/default/${s}"
	done
}
run_desktop() { out=$(REPLACING_VERSIONS=$1 USE=${USE_FLAGS:-amd64} postinst "${desktop}" 2>&1); rc=$?; }
run_core() { out=$(REPLACING_VERSIONS=${1-2026.3-r3} USE=${USE_FLAGS:-amd64} postinst "${core}" 2>&1); rc=$?; }

# expect NAME ENABLED_SERVICES [OUTPUT_PATTERN]: without a pattern the output
# must be empty
expect() {
	local got
	got=$(cd "${root}/etc/runlevels" && printf '%s\n' */* | grep -v '\*' | sort | xargs)
	if [[ ${rc} == 0 && ${got} == "$2" ]] &&
		if [[ -n ${3:-} ]]; then grep -q -- "$3" <<< "${out}"; else [[ -z ${out} ]]; fi; then
		echo "ok    $1"
	else
		printf 'FAIL  %s\n  exit %s, enabled: %s\n  output: %s\n' "$1" "${rc}" "${got}" "${out}"
		fail=1
	fi
}

ppd=default/power-profiles-daemon

new_root acpid
run_desktop 2026.3
expect "acpid enabled: switched" "default/acpid ${ppd}" '^elog power-profiles-daemon now'
target=$(readlink "${root}/etc/runlevels/${ppd}")
[[ ${target} == /etc/init.d/power-profiles-daemon ]] || { echo "FAIL  link points to ${target}"; fail=1; }
rm "${root}/etc/runlevels/${ppd}"
run_desktop 2026.3-r1
expect "removed by the user: not switched again" default/acpid

new_root pentoo-powersave
run_desktop 2026.2-r5
expect "pentoo-powersave enabled: switched and removed" "${ppd}" '^elog power-profiles-daemon now'

new_root pentoo-powersave power-profiles-daemon
run_desktop 2026.3
expect "already enabled: only pentoo-powersave removed" "${ppd}"

new_root
run_desktop 2026.3
expect "neither enabled: nothing" ""

new_root acpid
run_desktop ""
expect "new install: nothing" default/acpid

for other in laptop_mode cpupower; do
	new_root acpid "${other}"
	run_desktop 2026.3
	expect "${other} enabled: skipped" "$(printf '%s\n' default/acpid "default/${other}" | sort | xargs)" "^ewarn.*${other} is enabled"
done

new_root acpid
echo 'echo performance > /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor' > "${root}/etc/acpi/default.sh"
run_desktop 2026.3
expect "old acpid fork's default.sh: skipped" default/acpid '^ewarn.*default.sh sets the CPU'

new_root acpid
echo 'logger "ACPI event unhandled: $*"' > "${root}/etc/acpi/default.sh"
run_desktop 2026.3
expect "gentoo's default.sh: switched" "default/acpid ${ppd}" '^elog power-profiles-daemon now'

new_root acpid
rm "${root}/etc/init.d/power-profiles-daemon"
run_desktop 2026.3
expect "power-profiles-daemon not installed: skipped" default/acpid "^ewarn.*isn't installed"

new_root acpid
USE_FLAGS="amd64 pentoo-in-a-container" run_desktop 2026.3
expect "container: nothing" default/acpid

new_root acpid
USE_FLAGS=arm64 run_desktop 2026.3
expect "arm64: nothing" default/acpid

new_root pentoo-powersave
OLD_DESKTOP=1 run_core
expect "core before desktop: link kept" default/pentoo-powersave 'ewarn Run pentoo-updater'
run_desktop 2026.3
expect "core before desktop: then switched" "${ppd}" '^elog power-profiles-daemon now'

new_root pentoo-powersave
run_core
expect "core without an old desktop: link removed" "" 'ewarn Run pentoo-updater'

new_root acpid
run_core
expect "acpid without elogind: elogind enabled" "boot/elogind default/acpid" '^elog elogind now starts at boot'
target=$(readlink "${root}/etc/runlevels/boot/elogind")
[[ ${target} == /etc/init.d/elogind ]] || { echo "FAIL  link points to ${target}"; fail=1; }
rm "${root}/etc/runlevels/boot/elogind"
run_core 2026.3-r4
expect "elogind removed by the user: not enabled again" default/acpid 'ewarn Run pentoo-updater'

# expect_quiet NAME ENABLED_SERVICES: nothing said about elogind or acpid
expect_quiet() {
	expect "$1" "$2" 'ewarn Run pentoo-updater'
	if grep -qE 'elogind|acpid' <<< "${out}"; then
		printf 'FAIL  %s: output: %s\n' "$1" "${out}"
		fail=1
	fi
}

for runlevel in boot default; do
	new_root acpid
	ln -s /etc/init.d/elogind "${root}/etc/runlevels/${runlevel}/elogind"
	run_core
	expect_quiet "elogind in ${runlevel}: left alone" "$(printf '%s\n' default/acpid "${runlevel}/elogind" | sort | xargs)"
done

new_root
run_core
expect_quiet "no acpid: elogind not enabled" ""

new_root acpid
run_core ""
expect_quiet "new install: elogind not enabled" default/acpid

new_root acpid
USE_FLAGS="amd64 pentoo-in-a-container" run_core
expect_quiet "container: elogind not enabled" default/acpid

new_root acpid
rm "${root}/etc/init.d/elogind"
run_core
expect "elogind not installed: told to keep acpid" default/acpid 'emerge --noreplace sys-power/acpid'

exit "${fail}"
