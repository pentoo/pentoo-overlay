#!/bin/bash
# Tests that makemo builds one squashfs module per merged package: it emerges
# app-misc/screen and its dependency acct-group/utmp, neither installed in the
# image, and checks that each module in /mnt/cdrom/modules holds an installed
# file of its package and its /var/db/pkg entry.  Runs as root inside a
# pentoolinux/pentoo-core-ci container and installs packages, so it refuses
# to run anywhere else.  From the repository root on the host:
#
#   docker create --name portage gentoo/portage
#   docker run --rm --volumes-from portage -v "$PWD":/var/db/repos/pentoo:ro pentoolinux/pentoo-core-ci:latest bash /var/db/repos/pentoo/scripts/qa/test-makemo.sh
#
# Remove the portage volume container afterwards with: docker rm -v portage
# MAKEMO=<path> tests another makemo than the one in the repository.
set -u

if [ ! -e /.dockerenv ] && [ "${MAKEMO_TEST_ALLOW:-}" != yes ]; then
	echo "refusing to run outside a container (set MAKEMO_TEST_ALLOW=yes to override)" >&2
	exit 2
fi
if [ "$(id -u)" != 0 ]; then
	echo "must run as root" >&2
	exit 2
fi

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
candidates=("${src}"/pentoo/pentoo-livecd/files/makemo-*)
makemo=${MAKEMO:-${candidates[-1]}}
pkgs=(app-misc/screen acct-group/utmp)
modules=/mnt/cdrom/modules
fail=0
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

# the container can't unshare namespaces for portage's sandboxes
export FEATURES="-ipc-sandbox -network-sandbox -pid-sandbox"

for p in "${pkgs[@]}"; do
	if portageq has_version / "${p}"; then
		echo "FAIL ${p} is already installed in the image" >&2
		exit 2
	fi
done

if ! command -v mksquashfs > /dev/null || ! command -v unsquashfs > /dev/null; then
	emerge --oneshot --quiet --getbinpkg --usepkg sys-fs/squashfs-tools || exit 2
fi

install -m 755 "${makemo}" "${work}/makemo"
mkdir -p "${modules}"

echo "== makemo ${makemo}"
echo y | "${work}/makemo" "${pkgs[0]}"
echo "== makemo exited with $?"

for p in "${pkgs[@]}"; do
	vdb=$(compgen -G "/var/db/pkg/${p%/*}/${p#*/}-[0-9]*" | head -n 1)
	if [ -z "${vdb}" ]; then
		echo "FAIL ${p} was not merged"
		fail=1
		continue
	fi
	pf=${vdb##*/}
	module=${modules}/${pf}.lzm
	if [ ! -s "${module}" ]; then
		echo "FAIL ${pf}: ${module} is missing"
		fail=1
		continue
	fi
	listing=${work}/${pf}.list
	unsquashfs -l "${module}" > "${listing}"
	ok=1
	grep -qxF "squashfs-root/var/db/pkg/${p%/*}/${pf}" "${listing}" || {
		echo "FAIL ${pf}: no var/db/pkg/${p%/*}/${pf} in the module"
		ok=
	}
	found=
	while read -r type path _; do
		[ "${type}" = obj ] || continue
		if grep -qxF "squashfs-root${path}" "${listing}"; then
			found=${path}
			break
		fi
	done < "${vdb}/CONTENTS"
	[ -n "${found}" ] || {
		echo "FAIL ${pf}: none of the installed files is in the module"
		ok=
	}
	if [ -n "${ok}" ]; then
		echo "ok   ${pf}: ${found} and var/db/pkg/${p%/*}/${pf}"
	else
		fail=1
	fi
done

exit "${fail}"
