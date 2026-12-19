#!/bin/bash
# Test pentoo/pentoo-livecd/files/binary-driver-handler.initd-* with fake
# modprobe, emerge, portageq and lsmod commands and a fake pentoo-video-cards:
# each case sets what the fakes answer and checks the commands the init script
# ran.  Needs no root and no container.  From the repository root:
#
#   scripts/qa/test-binary-driver-handler.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
shopt -s nullglob
inits=("${src}"/pentoo/pentoo-livecd/files/binary-driver-handler.initd-*)
if [[ ${#inits[@]} -ne 1 ]]; then
	echo "FAIL: expected exactly one binary-driver-handler init script, found ${#inits[@]}"
	exit 1
fi
init=${inits[0]}

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir "${tmp}/bin"
log=${tmp}/log

cat > "${tmp}/bin/modprobe" <<'SHIM'
#!/bin/sh
echo "modprobe $*" >> "${BDH_LOG}"
[ "$*" = nvidia ] && exit "${BDH_MODPROBE_NVIDIA_RC:-0}"
exit 0
SHIM
cat > "${tmp}/bin/emerge" <<'SHIM'
#!/bin/sh
echo "emerge FEATURES=${FEATURES-} $*" >> "${BDH_LOG}"
exit "${BDH_EMERGE_RC:-0}"
SHIM
cat > "${tmp}/bin/lsmod" <<'SHIM'
#!/bin/sh
echo "lsmod $*" >> "${BDH_LOG}"
SHIM
cat > "${tmp}/bin/portageq" <<'SHIM'
#!/bin/sh
echo "portageq $*" >> "${BDH_LOG}"
case $1 in
	get_repo_path) echo /nonexistent ;;
	envvar) echo "${BDH_DISTDIR}" ;;
	has_version)
		case $3 in
			x11-drivers/nvidia-drivers) exit "${BDH_HAS_NVIDIA:-0}" ;;
			'<x11-drivers/nvidia-drivers-581') exit "${BDH_HAS_580:-1}" ;;
		esac
		exit 1
		;;
esac
SHIM
cat > "${tmp}/video-cards" <<'SHIM'
#!/bin/sh
echo "video-cards $*" >> "${BDH_LOG}"
echo "${BDH_WORD}"
SHIM
chmod +x "${tmp}"/bin/* "${tmp}/video-cards"
export PATH=${tmp}/bin:${PATH}
export BDH_LOG=${log}
export BDH_CMDLINE=${tmp}/cmdline
export BDH_VIDEO_CARDS=${tmp}/video-cards
export BDH_DISTDIR=${tmp}/distfiles
mkdir "${BDH_DISTDIR}" "${tmp}/nodistfiles"
touch "${BDH_DISTDIR}/NVIDIA-Linux-x86_64-580.95.05.run" \
	"${BDH_DISTDIR}/NVIDIA-Linux-x86_64-580.196.07.run" \
	"${BDH_DISTDIR}/NVIDIA-Linux-x86_64-595.58.03.run"

fail=0
n=0
emerge_cmd='emerge FEATURES=-getbinpkg --oneshot --nodeps --quiet-build --usepkg=n --getbinpkg=n =x11-drivers/nvidia-drivers-580.196.07*'
unload='modprobe -r nvidia_drm nvidia_modeset nvidia_uvm nvidia'

# run_case NAME EXPECTED_CALLS WORD [VAR=value...]
# EXPECTED_CALLS are the modprobe and emerge calls, newline separated.
# CMDLINE in the environment replaces the kernel command line.
run_case() {
	local name=$1 expected=$2 word=$3 got rc
	shift 3
	n=$((n + 1))
	: > "${log}"
	echo "${CMDLINE:-quiet splash}" > "${BDH_CMDLINE}"
	got=$(
		export BDH_WORD=${word}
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
	got=$(grep -E '^(modprobe|emerge) ' "${log}")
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

nl=$'\n'

CMDLINE="quiet notouchyvideo" run_case "notouchyvideo skips everything" "" 580
run_case "nvidia-drivers not installed" "" 580 BDH_HAS_NVIDIA=1
run_case "current" "" current
run_case "580 branch built and loaded" "${unload}${nl}${emerge_cmd}${nl}modprobe nvidia" 580
run_case "580 build fails, nouveau" "${unload}${nl}${emerge_cmd}${nl}modprobe nouveau" 580 BDH_EMERGE_RC=1
run_case "580 build ok, modprobe nvidia fails, nouveau" \
	"${unload}${nl}${emerge_cmd}${nl}modprobe nvidia${nl}modprobe nouveau" 580 BDH_MODPROBE_NVIDIA_RC=1
run_case "580 already installed" "modprobe nvidia" 580 BDH_HAS_580=0
run_case "580 already installed, modprobe fails, nouveau" \
	"modprobe nvidia${nl}modprobe nouveau" 580 BDH_HAS_580=0 BDH_MODPROBE_NVIDIA_RC=1
run_case "580 distfiles missing, nouveau" "modprobe nouveau" 580 BDH_DISTDIR="${tmp}/nodistfiles"
run_case "none (no NVIDIA GPU) does nothing" "" none
run_case "nouveau loads nouveau" "modprobe nouveau" nouveau
run_case "garbage output" "" "what is this"
run_case "empty output" "" ""
run_case "missing video-cards script" "" current BDH_VIDEO_CARDS="${tmp}/missing"

if ((fail)); then echo "${n} cases, some failed"; else echo "${n} cases, all passed"; fi
exit "${fail}"
