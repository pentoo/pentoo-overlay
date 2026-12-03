#!/bin/bash
# Tests the deprecated 17.1 profiles and pentoo-updater's switch of the 17.1
# amd64 and 17.0 x86 profiles to 23.0.  Runs as root inside a gentoo/stage3
# container and changes /etc/portage, so it refuses to run anywhere else.
# The amd64 and x86 cases need a stage3 of that arch.  From the repository
# root on the host:
#
#   docker create --name portage gentoo/portage
#   docker run --rm --volumes-from portage -v "$PWD":/var/db/repos/pentoo:ro gentoo/stage3 /var/db/repos/pentoo/scripts/qa/test-profile-migration.sh
#   docker run --rm --platform linux/386 --volumes-from portage -v "$PWD":/var/db/repos/pentoo:ro gentoo/stage3:i686-hardened-openrc /var/db/repos/pentoo/scripts/qa/test-profile-migration.sh
#
# Remove the portage volume container afterwards with: docker rm -v portage
# shellcheck disable=SC2016,SC2034,SC2329
# check runs its tests through eval, so they are single-quoted
set -u

if [ ! -e /.dockerenv ] && [ "${PROFILE_TEST_ALLOW:-}" != yes ]; then
	echo "refusing to run outside a container (set PROFILE_TEST_ALLOW=yes to override)" >&2
	exit 2
fi
if [ "$(id -u)" != 0 ]; then
	echo "must run as root" >&2
	exit 2
fi

repo=$(realpath "$(dirname "$(realpath "$0")")/../..")
updater=${repo}/scripts/pentoo-updater.sh
profiles=${repo}/profiles
linux=pentoo/hardened/linux
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
failed=0

mkdir -p /etc/portage/repos.conf
printf '[pentoo]\nlocation = %s\n' "${repo}" > /etc/portage/repos.conf/pentoo.conf

for f in profile_ok try_profile check_profile migrate_profile_23 print_rebuild_notice setup_env; do
	eval "$(sed -n "/^${f} \?() {/,/^}/p" "${updater}")"
	declare -F "${f}" > /dev/null || {
		echo "${f} not found in ${updater}" >&2
		exit 2
	}
done

emerge() {
	echo "emerge $*" >> "${work}/emerge"
}

check() {
	local desc=$1
	shift
	if "$@"; then
		echo "ok   ${desc}"
	else
		echo "FAIL ${desc}"
		failed=1
	fi
}

use_profile() {
	ln -sfn "../../${profiles#/}/$1" /etc/portage/make.profile
}

current() {
	readlink /etc/portage/make.profile | sed 's|.*/profiles/||'
}

deprecation() {
	python3 -c 'import portage
from portage.package.ebuild.deprecated_profile_check import deprecated_profile_check
deprecated_profile_check(portage.settings)' 2>&1
}

listed() {
	awk -v p="$1" '$1 !~ /^#/ && $2 == p { found = 1 } END { exit !found }' "${profiles}/profiles.desc"
}

migrate() {
	PROFILE_REBUILD=0
	migrate_profile_23 > "${work}/out" 2>&1
	rc=$?
	out=$(cat "${work}/out")
}

migrates() {
	local from=$1 to=$2 rebuild=$3
	use_profile "${from}"
	migrate
	check "${from}: migrate_profile_23 succeeds" [ "${rc}" = 0 ]
	check "${from}: switches to ${to}" [ "$(current)" = "${to}" ]
	check "${from}: says what it switched to" grep -qF "pentoo:${to}" <<< "${out}"
	check "${from}: no deprecation warning afterwards" eval '! deprecation | grep -q "profile is deprecated"'
	if [ "${rebuild}" = 1 ]; then
		check "${from}: asks for a rebuild, a non-binary profile" eval '[ "${PROFILE_REBUILD}" = 1 ] && grep -q "end of this run" <<< "${out}"'
	else
		check "${from}: no rebuild for a binary profile" eval '[ "${PROFILE_REBUILD}" = 0 ] && ! grep -q "end of this run" <<< "${out}"'
	fi
}

left_alone() {
	local p=$1
	use_profile "${p}"
	migrate
	check "${p}: left alone" eval '[ "${rc}" = 0 ] && [ "$(current)" = "${p}" ] && [ -z "${out}" ] && [ "${PROFILE_REBUILD}" = 0 ]'
}

case "${HOSTTYPE}" in
x86_64)
	old=${linux}/amd64_r1
	new=${linux}/amd64/23.0/split-usr
	for s in "" /binary /bleeding_edge; do
		target=$(head -n 1 "${profiles}/${old}${s}/deprecated" 2> /dev/null)
		check "${old}${s}: deprecated names ${new}${s}" [ "${target}" = "${new}${s}" ]
		check "${old}${s}: its replacement is a listed profile" listed "${new}${s}"
		use_profile "${old}${s}"
		warning=$(deprecation)
		check "${old}${s}: portage warns with the pentoo replacement" grep -qF "eselect profile set pentoo:${new}${s}" <<< "${warning}"
		check "${old}${s}: portage does not suggest a gentoo profile" eval '! grep -q "^ *default/linux" <<< "${warning}"'

		rebuild=1
		[ "${s}" != /binary ] || rebuild=0
		migrates "${old}${s}" "${new}${s}" "${rebuild}"
		check "${old}${s}: binhost is now amd64_23.0s-hardened" eval 'portageq envvar PORTAGE_BINHOST | grep -q "/amd64_23.0s-hardened/"'
	done
	for p in "${new}" "${new}/binary" "${new}/bleeding_edge" ${linux}/amd64/23.0 systems/default; do
		left_alone "${p}"
	done

	ln -sfn /nonexistent/${old} /etc/portage/make.profile
	migrate
	check "a 17.1 link outside this repo still switches" [ "$(current)" = "${new}" ]

	use_profile "${new}"
	out=$(
		readlink() {
			if [ "$1" = /lib ]; then echo lib64; else command readlink "$@"; fi
		}
		check_profile 2>&1
	)
	rc=$?
	check "check_profile stops on the 17.0 /lib -> lib64 layout" eval '[ "${rc}" = 1 ] && grep -q "no longer supported" <<< "${out}"'
	out=$(check_profile 2>&1)
	rc=$?
	check "check_profile passes a 23.0 system" eval '[ "${rc}" = 0 ] && [ -z "${out}" ] && [ "$(current)" = "${new}" ]'
	;;
i?86)
	new=${linux}/x86/23.0/i686/split-usr
	migrates ${linux}/x86 "${new}" 1
	migrates ${linux}/x86/binary "${new}" 1
	migrates ${linux}/x86/bleeding_edge "${new}/bleeding_edge" 1
	check "${new}: CHOST stays i686-pc-linux-gnu" eval '[ "$(portageq envvar CHOST 2> /dev/null)" = i686-pc-linux-gnu ]'
	check "${new}: ARCH is x86" eval '[ "$(portageq envvar ARCH 2> /dev/null)" = x86 ]'
	check "${new}: inherits pentoo/arch/x86" eval 'python3 -c "import portage; print(*portage.settings.profiles, sep=chr(10))" 2> /dev/null | grep -q "/profiles/pentoo/arch/x86$"'
	for p in "${new}" "${new}/bleeding_edge" ${linux}/x86/23.0/i486/split-usr ${linux}/x86/23.0/i486; do
		left_alone "${p}"
	done

	use_profile ${linux}/x86
	out=$(check_profile 2>&1)
	check "check_profile switches the deleted 17.0 x86 profile, not the repair" eval '[ "$(current)" = "${new}" ] && ! grep -q "needs to be reset" <<< "${out}"'
	;;
*)
	echo "no cases for ${HOSTTYPE}" >&2
	exit 2
	;;
esac

notice=$(print_rebuild_notice)
for cmd in 'emerge --oneshot sys-devel/binutils' 'emerge --oneshot --nodeps sys-devel/gcc' 'emerge --oneshot sys-libs/glibc' 'emerge --oneshot dev-build/libtool' 'emerge --emptytree @world'; do
	check "the rebuild notice lists: ${cmd}" grep -qF "${cmd}" <<< "${notice}"
done

for subarch in amd64 pentium-m; do
	PROFILE_ARCH=
	clst_subarch=${subarch} setup_env > /dev/null 2>&1
	check "setup_env (${subarch}): the repair profile pentoo/hardened/linux/${PROFILE_ARCH} is listed" listed "pentoo/hardened/linux/${PROFILE_ARCH}"
done
check "setup_env (amd64): the repair profile has a binary variant" eval 'clst_subarch=amd64 setup_env > /dev/null 2>&1; listed "pentoo/hardened/linux/${PROFILE_ARCH}/binary"'
check "the updater ran no emerge" [ ! -e "${work}/emerge" ]

if [ "${failed}" = 0 ]; then
	echo "all profile migration tests passed (${HOSTTYPE})"
else
	echo "some profile migration tests FAILED (${HOSTTYPE})"
fi
exit "${failed}"
