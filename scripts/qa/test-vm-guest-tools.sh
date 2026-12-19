#!/bin/bash
# Test pentoo/pentoo-livecd/files/vm-guest-tools.initd-* with a fake
# rc-service: each case sets the DMI vendor and what the fake answers, and
# checks the rc-service calls the init script made.  Needs no root and no
# container.  From the repository root:
#
#   scripts/qa/test-vm-guest-tools.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
shopt -s nullglob
inits=("${src}"/pentoo/pentoo-livecd/files/vm-guest-tools.initd-*)
if [[ ${#inits[@]} -ne 1 ]]; then
	echo "FAIL: expected exactly one vm-guest-tools init script, found ${#inits[@]}"
	exit 1
fi
init=${inits[0]}

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir "${tmp}/bin"
log=${tmp}/log

cat > "${tmp}/bin/rc-service" <<'SHIM'
#!/bin/sh
echo "rc-service $*" >> "${VMGT_LOG}"
if [ "$1" = -e ]; then
	exit "${VMGT_EXISTS_RC:-0}"
fi
exit "${VMGT_START_RC:-0}"
SHIM
chmod +x "${tmp}"/bin/*
export PATH=${tmp}/bin:${PATH}
export VMGT_LOG=${log}
export VMGT_DMI=${tmp}/sys_vendor

fail=0
n=0

# run_case NAME EXPECTED_START_CALLS VENDOR [VAR=value...]
# VENDOR "-" leaves the vendor file missing.
run_case() {
	local name=$1 expected=$2 vendor=$3 got rc
	shift 3
	n=$((n + 1))
	: > "${log}"
	rm -f "${VMGT_DMI}"
	[[ ${vendor} == - ]] || echo "${vendor}" > "${VMGT_DMI}"
	got=$(
		for v in "$@"; do export "${v?}"; done
		# shellcheck disable=SC2329 # called by the sourced init script
		{
			ebegin() { :; }
			einfo() { :; }
			ewarn() { :; }
			eerror() { :; }
			eend() { return "${1:-0}"; }
		}
		# shellcheck disable=SC1090
		. "${init}"
		start
		echo "rc=$?"
	)
	rc=$(grep '^rc=' <<< "${got}")
	got=$(grep -E '^rc-service (vmware-tools|-e)' "${log}" | grep -v '^rc-service -e')
	if [[ ${rc} != rc=0 ]]; then
		echo "FAIL ${name}: start returned '${rc}'"
		fail=1
	elif [[ ${got} != "${expected}" ]]; then
		echo "FAIL ${name}: unexpected calls"
		echo "  expected:"
		printf '    %s\n' "${expected:-(none)}"
		echo "  got:"
		printf '    %s\n' "${got:-(none)}"
		fail=1
	else
		echo "ok   ${name}"
	fi
}

start_call='rc-service vmware-tools start'

run_case "VMware with vmware-tools" "${start_call}" "VMware, Inc."
run_case "VMware without vmware-tools" "" "VMware, Inc." VMGT_EXISTS_RC=1
run_case "QEMU" "" "QEMU"
run_case "VirtualBox" "" "innotek GmbH"
run_case "missing vendor file" "" -
run_case "vmware-tools start fails" "${start_call}" "VMware, Inc." VMGT_START_RC=1

if ((fail)); then echo "${n} cases, some failed"; else echo "${n} cases, all passed"; fi
exit "${fail}"
