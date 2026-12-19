#!/bin/bash
# Test scripts/pentoo-video-cards against the cases in scripts/qa/video-cards/cases:
# each case builds a fake sysfs with its PCI devices and checks the VIDEO_CARDS
# line and that the comments contain the expected text.  Needs no root and no
# container.  From the repository root:
#
#   scripts/qa/test-video-cards.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
script=${src}/scripts/pentoo-video-cards
data=${src}/scripts/qa/video-cards
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail=0
n=0

while IFS='|' read -r name arch devices expected text; do
	case ${name} in '' | '#'*) continue ;; esac
	n=$((n + 1))
	sys=${tmp}/${name}
	slot=0
	for d in ${devices}; do
		IFS=: read -r class vendor device <<< "${d}"
		dir=${sys}/bus/pci/devices/0000:0${slot}:00.0
		mkdir -p "${dir}"
		echo "0x${class}" > "${dir}/class"
		echo "0x${vendor}" > "${dir}/vendor"
		echo "0x${device}" > "${dir}/device"
		slot=$((slot + 1))
	done
	mkdir -p "${sys}/bus/pci/devices"
	if ! out=$(SYSFS=${sys} PCI_IDS=${data}/pci.ids ARCH=${arch} "${script}" 2>&1); then
		echo "FAIL ${name}: exited non-zero"
		printf '    %s\n' "${out//$'\n'/$'\n'    }"
		fail=1
		continue
	fi
	got=$(grep '^VIDEO_CARDS=' <<< "${out}")
	ok=1
	[ "${got}" = "VIDEO_CARDS=\"${expected}\"" ] || ok=
	[ "$(grep -c '^VIDEO_CARDS=' <<< "${out}")" = 1 ] || ok=
	[ "$(grep -vc -e '^#' -e '^VIDEO_CARDS=' <<< "${out}")" = 0 ] || ok=
	grep '^#' <<< "${out}" | grep -qF -- "${text}" || ok=
	if [ -n "${ok}" ]; then
		echo "ok   ${name}: ${got}"
	else
		echo "FAIL ${name}: expected VIDEO_CARDS=\"${expected}\" and a comment containing '${text}', got:"
		printf '    %s\n' "${out//$'\n'/$'\n'    }"
		fail=1
	fi
done < "${data}/cases"

if ! SYSFS=${tmp}/no-such-dir PCI_IDS=/dev/null "${script}" | grep -q '^VIDEO_CARDS=""$'; then
	echo "FAIL a missing sysfs must give an empty VIDEO_CARDS"
	fail=1
fi

if [ "${n}" = 0 ]; then
	echo "FAIL no cases read"
	fail=1
fi
[ "${fail}" = 0 ] && echo "all ${n} cases passed"
exit "${fail}"
