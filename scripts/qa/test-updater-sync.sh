#!/bin/bash
# Tests that pentoo-updater still syncs, and repairs the profile afterwards,
# when the profile is broken before the sync, and that it runs the synced
# pentoo-updater when the sync changed it.  The pentoo repo syncs with git
# from a local remote whose master moves from an older commit of this
# checkout to HEAD, so the checkout needs its history.  Runs as root inside
# a pentoolinux/pentoo-core-ci container (it has git) and changes /etc/portage,
# so it refuses to run anywhere else.  From the repository root on the host:
#
#   docker create --name portage gentoo/portage
#   docker run --rm --volumes-from portage -v "$PWD":/src:ro pentoolinux/pentoo-core-ci /src/scripts/qa/test-updater-sync.sh
#
# Remove the portage volume container afterwards with: docker rm -v portage
# shellcheck disable=SC2016,SC2034,SC2329
# check runs its tests through eval, so they are single-quoted, and the
# updater's functions read the variables set here
set -u

if [ ! -e /.dockerenv ] && [ "${SYNC_TEST_ALLOW:-}" != yes ]; then
	echo "refusing to run outside a container (set SYNC_TEST_ALLOW=yes to override)" >&2
	exit 2
fi
if [ "$(id -u)" != 0 ]; then
	echo "must run as root" >&2
	exit 2
fi

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
updater=${src}/scripts/pentoo-updater.sh
repo=/var/db/repos/pentoo
remote=/srv/pentoo.git
timestamp=/var/db/repos/gentoo/metadata/timestamp.chk
work=$(mktemp -d)
failed=0
# the commit before the pentoo/overlay/linux/amd64/23.0/split-usr profile was added
old=e472038a5e2e56fce242a80205eae5814c69da4c
overlay=pentoo/overlay/linux/amd64/23.0/split-usr
hardened=pentoo/hardened/linux/amd64/23.0/split-usr

cp -a "${timestamp}" "${work}/timestamp.chk"
trap 'cp -a "${work}/timestamp.chk" "${timestamp}"; rm -rf "${work}"' EXIT

git config --global --add safe.directory "${src}"
new=$(git -C "${src}" rev-parse HEAD) || exit 2
git -C "${src}" cat-file -e "${old}^{commit}" 2> /dev/null || {
	echo "${old} is not in ${src}, a checkout with its history is needed" >&2
	exit 2
}
git -C "${src}" show "${old}:profiles/${overlay}/parent" > /dev/null 2>&1 && {
	echo "${overlay} already exists in ${old}" >&2
	exit 2
}
git -C "${src}" show "${new}:profiles/${overlay}/parent" > /dev/null 2>&1 || {
	echo "${overlay} is not in HEAD" >&2
	exit 2
}

git init -q --bare -b master "${remote}"
git config --system --add safe.directory "${remote}"
git -C "${remote}" fetch -q "${src}" "+${new}:refs/heads/new" || exit 2

rm -rf /etc/portage/repos.conf
mkdir -p /etc/portage/repos.conf
printf '[DEFAULT]\nmain-repo = gentoo\n\n[gentoo]\nlocation = /var/db/repos/gentoo\nauto-sync = no\n' > /etc/portage/repos.conf/gentoo.conf
printf '[pentoo]\nlocation = %s\nsync-type = git\nsync-uri = %s\nauto-sync = yes\n' "${repo}" "${remote}" > /etc/portage/repos.conf/pentoo.conf

for f in profile_ok try_profile check_profile migrate_profile_23 pre_sync_fixes do_sync reexec_if_updated profile_and_sync; do
	eval "$(sed -n "/^${f} \?() {/,/^}/p" "${updater}")"
	declare -F "${f}" > /dev/null || {
		echo "${f} not found in ${updater}" >&2
		exit 2
	}
done

mkdir -p "${work}/bin"
cat > "${work}/bin/env" << EOF
#!/bin/sh
if [ "\$1" = PENTOO_UPDATER_REEXEC=1 ]; then
	echo "\$*" > "${work}/reexec"
	exit 0
fi
exec /usr/bin/env "\$@"
EOF
chmod +x "${work}/bin/env"
export PATH=${work}/bin:${PATH}

getuto() {
	:
}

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

# the local repo at $1, the remote at $2
repos() {
	rm -rf "${repo}"
	git -C "${remote}" update-ref refs/heads/master "$1"
	git clone -q "${remote}" "${repo}" || exit 2
	git -C "${remote}" update-ref refs/heads/master "$2"
}

last_sync() {
	date -u -R --date="$1" > "${timestamp}"
}

use_profile() {
	if [ -n "$1" ]; then
		ln -sfn "$1" /etc/portage/make.profile
	else
		rm -f /etc/portage/make.profile
	fi
}

current() {
	readlink /etc/portage/make.profile | sed 's|.*/profiles/||'
}

synced() {
	[ "$(git -C "${repo}" rev-parse HEAD)" = "$(git -C "${remote}" rev-parse master)" ]
}

# runs profile_and_sync as main_checks does; $1 is the repair fallback
run() {
	rm -f "${work}/reexec"
	(
		PROFILE_ARCH=$1
		clst_target=
		NO_SYNC=
		UPDATER_PATH=${repo}/scripts/pentoo-updater.sh
		UPDATER_SUM=$(sha256sum < "${UPDATER_PATH}")
		profile_and_sync
	) > "${work}/out" 2>&1
	rc=$?
	out=$(cat "${work}/out")
}

reexec_off() {
	export PENTOO_UPDATER_REEXEC=1
}

reexec_on() {
	unset PENTOO_UPDATER_REEXEC
}

reexec_off

echo "# a profile that only the sync brings, with no working fallback"
repos "${old}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/${overlay}"
run amd64/23.0/nonexistent
check "does not stop before the sync" grep -qF "can't be repaired yet, syncing" <<< "${out}"
check "syncs the pentoo repo" synced
check "repairs the profile after the sync" eval '[ "$(current)" = "${overlay}" ] && profile_ok'
check "finishes without error" [ "${rc}" = 0 ]

echo "# the same within an hour of the last sync"
repos "${old}" "${new}"
last_sync '-5 minutes'
use_profile "../../${repo#/}/profiles/${overlay}"
run amd64/23.0/nonexistent
check "syncs only pentoo" grep -qF "syncing only pentoo to fix the profile" <<< "${out}"
check "syncs the pentoo repo" synced
check "repairs the profile after the sync" eval '[ "$(current)" = "${overlay}" ] && profile_ok'
check "finishes without error" [ "${rc}" = 0 ]

echo "# a working profile within an hour of the last sync"
repos "${old}" "${new}"
last_sync '-5 minutes'
use_profile "../../${repo#/}/profiles/${hardened}"
run amd64/23.0/split-usr
check "skips the sync" eval 'grep -qF "skipping" <<< "${out}" && ! synced'
check "keeps the profile" [ "$(current)" = "${hardened}" ]
check "finishes without error" [ "${rc}" = 0 ]

echo "# a profile the sync does not bring either"
repos "${old}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/pentoo/hardened/linux/nonexistent"
run amd64/23.0/nonexistent
check "does not stop before the sync" grep -qF "can't be repaired yet, syncing" <<< "${out}"
check "syncs the pentoo repo" synced
check "stops after the sync" eval '[ "${rc}" = 1 ] && grep -qF "failed to automatically fix it" <<< "${out}"'
check "leaves the profile link as it was" [ "$(current)" = pentoo/hardened/linux/nonexistent ]

echo "# the sync fails"
repos "${old}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/${overlay}"
mv "${remote}" "${remote}.away"
run amd64/23.0/nonexistent
mv "${remote}.away" "${remote}"
check "stops with the sync error" eval '[ "${rc}" = 1 ] && grep -qF "emaint sync failed" <<< "${out}"'
check "leaves the profile link as it was" [ "$(current)" = "${overlay}" ]

mkdir -p "${work}/badparent" "${work}/badeapi"
echo 5 > "${work}/badparent/eapi"
printf 'gentoo:default/linux/amd64/16.0/hardened\npentoo:pentoo/base\n' > "${work}/badparent/parent"
echo 99 > "${work}/badeapi/eapi"
echo 'pentoo:pentoo/base' > "${work}/badeapi/parent"
for state in "a missing parent:${work}/badparent" "an unsupported EAPI:${work}/badeapi" "no make.profile:"; do
	echo "# ${state%%:*}, repaired before the sync"
	repos "${old}" "${new}"
	last_sync '-1 day'
	use_profile "${state#*:}"
	run amd64/23.0/split-usr
	check "repairs it before the sync" eval '! grep -qF "syncing the repositories first" <<< "${out}" && grep -qF "Profile set successfully" <<< "${out}"'
	check "syncs the pentoo repo" synced
	check "ends on the fallback profile" eval '[ "$(current)" = "${hardened}" ] && profile_ok'
	check "finishes without error" [ "${rc}" = 0 ]
done

reexec_on
echo "# the sync changes pentoo-updater"
repos "${old}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/${hardened}"
check "the updater differs between the two commits" eval '! git -C "${src}" diff --quiet "${old}" "${new}" -- scripts/pentoo-updater.sh'
run amd64/23.0/split-usr
check "runs the synced pentoo-updater without syncing again" eval '[ "$(cat "${work}/reexec" 2> /dev/null)" = "PENTOO_UPDATER_REEXEC=1 NO_SYNC=true ${BASH} ${repo}/scripts/pentoo-updater.sh" ]'
check "the synced pentoo-updater is HEAD's" eval '[ "$(git -C "${src}" show "${new}:scripts/pentoo-updater.sh" | sha256sum)" = "$(sha256sum < "${repo}/scripts/pentoo-updater.sh")" ]'

echo "# the sync leaves pentoo-updater as it is"
repos "${new}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/${hardened}"
run amd64/23.0/split-usr
check "does not run it again" [ ! -e "${work}/reexec" ]
check "finishes without error" [ "${rc}" = 0 ]

echo "# a run that is already the re-executed one"
repos "${old}" "${new}"
last_sync '-1 day'
use_profile "../../${repo#/}/profiles/${hardened}"
reexec_off
run amd64/23.0/split-usr
check "does not run it again" [ ! -e "${work}/reexec" ]
check "finishes without error" [ "${rc}" = 0 ]

check "no emerge ran" [ ! -e "${work}/emerge" ]

if [ "${failed}" = 0 ]; then
	echo "all updater sync tests passed"
else
	echo "some updater sync tests FAILED"
fi
exit "${failed}"
