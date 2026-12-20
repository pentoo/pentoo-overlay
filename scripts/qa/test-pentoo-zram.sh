#!/bin/bash
# Test pentoo/pentoo-core/files/pentoo-zram.initd-* against a fake zram sysfs
# directory and device, with fake modprobe, mkswap, swapon and swapoff: each
# case sets the config and what the fakes do, then checks the calls, the
# values written to sysfs and the exit status.  Needs no root and no
# container.  From the repository root:
#
#   scripts/qa/test-pentoo-zram.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
shopt -s nullglob
inits=("${src}"/pentoo/pentoo-core/files/pentoo-zram.initd-*)
if [[ ${#inits[@]} -ne 1 ]]; then
	echo "FAIL: expected exactly one pentoo-zram init script, found ${#inits[@]}"
	exit 1
fi
init=${inits[0]}

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir "${tmp}/bin"
log=${tmp}/log

for cmd in mkswap swapon swapoff; do
	cat > "${tmp}/bin/${cmd}" <<SHIM
#!/bin/sh
echo "${cmd} \$*" >> "\${PZ_LOG}"
exit "\${PZ_${cmd^^}_RC:-0}"
SHIM
done
cat > "${tmp}/bin/modprobe" <<'SHIM'
#!/bin/sh
echo "modprobe $*" >> "${PZ_LOG}"
[ "${PZ_MODPROBE_RC:-0}" = 0 ] || exit "${PZ_MODPROBE_RC}"
mkdir -p "${PENTOO_ZRAM_SYSFS}"
echo 0 > "${PENTOO_ZRAM_SYSFS}/initstate"
SHIM
chmod +x "${tmp}"/bin/*
export PATH=${tmp}/bin:${PATH}
export PZ_LOG=${log}
export PENTOO_ZRAM_SYSFS=${tmp}/sys/zram0
export PENTOO_ZRAM_DEV=${tmp}/dev/zram0
export PENTOO_ZRAM_MEMINFO=${tmp}/meminfo
export PENTOO_ZRAM_SWAPS=${tmp}/swaps
dev=${PENTOO_ZRAM_DEV}
sys=${PENTOO_ZRAM_SYSFS}

printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\n' > "${PENTOO_ZRAM_MEMINFO}"

fail=0
n=0

# setup [initialized] [no-sysfs] [in-swaps] [bad-algorithm]
setup() {
	local opt
	rm -rf "${tmp:?}/sys" "${tmp:?}/dev"
	mkdir -p "${tmp}/dev" "${sys}"
	: > "${dev}"
	echo 0 > "${sys}/initstate"
	printf 'Filename\tType\tSize\tUsed\tPriority\n' > "${PENTOO_ZRAM_SWAPS}"
	for opt in "$@"; do
		case "${opt}" in
			initialized) echo 1 > "${sys}/initstate" ;;
			no-sysfs) rm -rf "${sys}" ;;
			in-swaps) printf '%s partition\t100\t0\t10\n' "${dev}" >> "${PENTOO_ZRAM_SWAPS}" ;;
			bad-algorithm) mkdir "${sys}/comp_algorithm" ;;
		esac
	done
}

# run_case NAME ACTION EXPECTED_RC EXPECTED_CALLS EXPECTED_SYSFS [VAR=value...]
# EXPECTED_SYSFS is "file=value ..." for files under the fake sysfs directory.
run_case() {
	local name=$1 action=$2 expected_rc=$3 expected=$4 sysfs_want=$5 got rc kv f want have bad=
	shift 5
	n=$((n + 1))
	: > "${log}"
	rc=$(
		for v in "$@"; do export "${v?}"; done
		# shellcheck disable=SC2329 # called by the sourced init script
		{
			ebegin() { :; }
			einfo() { :; }
			ewarn() { :; }
			eerror() { :; }
			eend() { return "${1:-0}"; }
		}
		set +u
		# shellcheck disable=SC1090
		. "${init}"
		"${action}" > /dev/null 2>&1
		echo "$?"
	)
	got=$(sed "s|${tmp}|T|g" "${log}")
	for kv in ${sysfs_want}; do
		f=${kv%%=*}
		want=${kv#*=}
		have=$(cat "${sys}/${f}" 2> /dev/null)
		[[ ${have} == "${want}" ]] || bad+=" ${f}='${have}' (expected '${want}')"
	done
	if [[ ${rc} != "${expected_rc}" ]]; then
		echo "FAIL ${name}: ${action} returned ${rc}, expected ${expected_rc}"
		fail=1
	elif [[ ${got} != "${expected}" ]]; then
		echo "FAIL ${name}: unexpected calls"
		echo "  expected:"
		printf '    %s\n' "${expected:-(none)}"
		echo "  got:"
		printf '    %s\n' "${got:-(none)}"
		fail=1
	elif [[ -n ${bad} ]]; then
		echo "FAIL ${name}: sysfs${bad}"
		fail=1
	else
		echo "ok   ${name}"
	fi
}

on="mkswap T/dev/zram0
swapon -p 10 T/dev/zram0"

setup
run_case "default: 17% of RAM, zstd, priority 10" start 0 "${on}" "disksize=2720000k comp_algorithm=zstd"
setup
run_case "ZRAM_PERCENT=50" start 0 "${on}" "disksize=8000000k" ZRAM_PERCENT=50
setup
run_case "ZRAM_PERCENT=5 is 5%" start 0 "${on}" "disksize=800000k" ZRAM_PERCENT=5
setup
run_case "ZRAM_PERCENT=100 is all of RAM" start 0 "${on}" "disksize=16000000k" ZRAM_PERCENT=100
setup
run_case "ZRAM_ABSOLUTE wins over ZRAM_PERCENT" start 0 "${on}" "disksize=4G" ZRAM_ABSOLUTE=4G ZRAM_PERCENT=50
setup
run_case "ZRAM_PERCENT not a number" start 1 "" "" ZRAM_PERCENT=half
setup
run_case "ZRAM_ALGORITHM and ZRAM_PRIORITY" start 0 "mkswap T/dev/zram0
swapon -p 5 T/dev/zram0" "comp_algorithm=lz4" ZRAM_ALGORITHM=lz4 ZRAM_PRIORITY=5
setup bad-algorithm
run_case "algorithm the kernel lacks: kernel default" start 0 "${on}" "disksize=2720000k"
setup no-sysfs
run_case "zram not loaded: modprobe" start 0 "modprobe zram
${on}" "disksize=2720000k"
setup no-sysfs
run_case "modprobe fails" start 1 "modprobe zram" "" PZ_MODPROBE_RC=1
setup initialized in-swaps
run_case "restart: swapoff and reset first" start 0 "swapoff T/dev/zram0
${on}" "reset=1 disksize=2720000k"
setup initialized in-swaps
run_case "restart, swapoff fails" start 1 "swapoff T/dev/zram0" "" PZ_SWAPOFF_RC=1
setup
run_case "mkswap fails" start 1 "mkswap T/dev/zram0" "" PZ_MKSWAP_RC=1
setup
run_case "swapon fails" start 1 "${on}" "" PZ_SWAPON_RC=1
setup initialized in-swaps
run_case "stop" stop 0 "swapoff T/dev/zram0" "reset=1"
setup initialized
run_case "stop, not swapping" stop 0 "" "reset=1"
setup no-sysfs
run_case "stop, zram not loaded" stop 0 "" ""

if ((fail)); then echo "${n} cases, some failed"; else echo "${n} cases, all passed"; fi
exit "${fail}"
