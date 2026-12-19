#!/bin/bash
# Test the open-vm-tools fork check of scripts/qa/video-cards-resolve.sh
# (check_ovt_fork) without docker or a gentoo tree: gentoo's package is
# rebuilt from the overlay's fork by putting [-video_cards_vmware] back, then
# each case changes a copy of it or of the fork and checks the result.  From
# the repository root:
#
#   scripts/qa/test-ovt-fork-check.sh
set -u

top=$(realpath "$(dirname "$(realpath "$0")")/../..")
fork=${top}/app-emulation/open-vm-tools

eval "$(sed -n '/^ovt_filter() {/,/^}/p; /^check_ovt_fork() {/,/^}/p' "${top}/scripts/qa/video-cards-resolve.sh")"
if ! declare -F ovt_filter check_ovt_fork > /dev/null; then
	echo "FAIL: ovt_filter or check_ovt_fork not found in scripts/qa/video-cards-resolve.sh"
	exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

add_block() {
	sed -i -e 's|^\(\t*>=media-libs/mesa-25\.2\)$|\1[-video_cards_vmware]|' \
		-e 's|^\(\t*x11-libs/libdrm\)$|\1[-video_cards_vmware]|' "$@"
}

# a fresh gentoo copy in ${tmp}/gentoo and overlay in ${tmp}/src
setup() {
	rm -rf "${tmp:?}/gentoo" "${tmp:?}/src"
	mkdir -p "${tmp}/src/app-emulation"
	cp -r "${fork}" "${tmp}/gentoo"
	cp -r "${fork}" "${tmp}/src/app-emulation/"
	rm -f "${tmp}/gentoo/Manifest"
	sed -i '/^# pentoo:/d' "${tmp}"/gentoo/*.ebuild
	add_block "${tmp}"/gentoo/*.ebuild
}

failed=0
cases=0
# run_case name expected: expected is "ok" or text the FAIL message must contain
run_case() {
	local name=$1 expected=$2 out line
	cases=$((cases + 1))
	out=$(
		fails=0
		# shellcheck disable=SC2329 # called by check_ovt_fork
		fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
		OVT_GENTOO_DIR=${tmp}/gentoo src=${tmp}/src check_ovt_fork
		echo "fails=${fails}"
	)
	if [ "${expected}" = ok ]; then
		if [[ ${out} == *"fails=0"* && ${out} == *"files/ and metadata.xml are identical"* ]]; then
			echo "ok   ${name}"
			return
		fi
	elif [[ ${out} != *"fails=0"* && ${out} == *"FAIL: "*"${expected}"* ]]; then
		echo "ok   ${name}"
		return
	fi
	echo "FAIL: ${name}: expected ${expected}, got:"
	while IFS= read -r line; do echo "      ${line}"; done <<< "${out}"
	failed=$((failed + 1))
}

setup
if ! grep -q -e '-video_cards_vmware' "${tmp}"/gentoo/*.ebuild; then
	echo "FAIL: couldn't put [-video_cards_vmware] back into the fork's ebuilds; add_block needs updating"
	exit 1
fi
run_case "the fork matches gentoo" ok

setup
ebuilds=("${tmp}"/gentoo/*.ebuild)
first=${ebuilds[0]##*/}
cp "${tmp}/gentoo/${first}" "${tmp}/gentoo/open-vm-tools-99.0.0.ebuild"
run_case "gentoo has another version" "only in gentoo: open-vm-tools-99.0.0.ebuild"

setup
sed -i 's|^DESCRIPTION=.*|DESCRIPTION="changed"|' "${tmp}/gentoo/${first}"
run_case "gentoo changed a line outside resolutionkms" "${first} differs between gentoo and the overlay outside the resolutionkms dependencies"

setup
echo "# changed" >> "${tmp}/gentoo/files/open-vm-tools.confd"
run_case "gentoo changed files/" "files/ of app-emulation/open-vm-tools differs"

setup
echo "<!-- changed -->" >> "${tmp}/gentoo/metadata.xml"
run_case "gentoo changed metadata.xml" "metadata.xml of app-emulation/open-vm-tools differs"

setup
sed -i 's|\[-video_cards_vmware\]||' "${tmp}"/gentoo/*.ebuild
run_case "gentoo dropped the block" "gentoo no longer blocks video_cards_vmware"

setup
add_block "${tmp}/src/app-emulation/open-vm-tools/${first}"
run_case "the fork has the block again" "the resolutionkms dependencies of ${first} in the overlay still mention video_cards_vmware"

echo
if [ "${failed}" = 0 ]; then
	echo "all ${cases} cases passed"
else
	echo "${failed} of ${cases} cases failed"
	exit 1
fi
