#!/bin/bash
# Test pentoo/pentoo-core/files/pentoo-video-cards against the cases in scripts/qa/video-cards/cases:
# each case builds a fake sysfs with its PCI devices and checks the VIDEO_CARDS
# line, that the comments contain the expected text and the --nvidia word.
# Then it tests the options and --write on temporary roots.  Needs no root and
# no container.  From the repository root:
#
#   scripts/qa/test-video-cards.sh
set -u

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
script=${src}/pentoo/pentoo-core/files/pentoo-video-cards
data=${src}/scripts/qa/video-cards
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail=0
n=0

# build_sysfs DIR CLASS:VENDOR:DEVICE... creates a fake sysfs with the devices.
build_sysfs() {
	local sys=$1 slot=0 d class vendor device dir
	shift
	mkdir -p "${sys}/bus/pci/devices"
	for d in "$@"; do
		IFS=: read -r class vendor device <<< "${d}"
		dir=${sys}/bus/pci/devices/0000:0${slot}:00.0
		mkdir -p "${dir}"
		echo "0x${class}" > "${dir}/class"
		echo "0x${vendor}" > "${dir}/vendor"
		echo "0x${device}" > "${dir}/device"
		slot=$((slot + 1))
	done
}

while IFS='|' read -r name arch devices expected text nvidia; do
	case ${name} in '' | '#'*) continue ;; esac
	n=$((n + 1))
	sys=${tmp}/${name}
	# shellcheck disable=SC2086
	build_sysfs "${sys}" ${devices}
	if ! out=$(SYSFS=${sys} PCI_IDS=${data}/pci.ids ARCH=${arch} bash "${script}" 2>&1); then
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
	got_nvidia=$(SYSFS=${sys} PCI_IDS=${data}/pci.ids ARCH=${arch} bash "${script}" --nvidia 2>&1)
	[ "${got_nvidia}" = "${nvidia}" ] || ok=
	if [ -n "${ok}" ]; then
		echo "ok   ${name}: ${got} --nvidia ${got_nvidia}"
	else
		echo "FAIL ${name}: expected VIDEO_CARDS=\"${expected}\", a comment containing '${text}' and --nvidia '${nvidia}' (got '${got_nvidia}'), got:"
		printf '    %s\n' "${out//$'\n'/$'\n'    }"
		fail=1
	fi
done < "${data}/cases"

if ! SYSFS=${tmp}/no-such-dir PCI_IDS=/dev/null bash "${script}" | grep -q '^VIDEO_CARDS=""$'; then
	echo "FAIL a missing sysfs must give an empty VIDEO_CARDS"
	fail=1
fi

# --- options and --write ---
check() {
	local name=$1
	shift
	if "$@"; then
		echo "ok   ${name}"
	else
		echo "FAIL ${name}"
		fail=1
	fi
}

run() {
	SYSFS=${sys} PCI_IDS=${data}/pci.ids ARCH=x86_64 bash "${script}" "$@"
}

# tree_sum prints a checksum of every file and its path under the root.
tree_sum() {
	(cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum)
}

count() {
	grep -c "$1" "$2" || true
}

# expect_rc NAME CODE COMMAND... checks the exit status of the command.
expect_rc() {
	local name=$1 want=$2 rc=0
	shift 2
	"$@" > /dev/null 2>&1 || rc=$?
	if [ "${rc}" = "${want}" ]; then
		echo "ok   ${name}"
	else
		echo "FAIL ${name}: exit ${rc}, expected ${want}"
		fail=1
	fi
}

build_sysfs "${tmp}/pascal" 030000:10de:1b80
build_sysfs "${tmp}/ampere" 030000:10de:2204
build_sysfs "${tmp}/intel" 030000:8086:9a49
sys=${tmp}/pascal

expect_rc "an unknown option exits 2" 2 run --bogus
expect_rc "a stray argument exits 2" 2 run extra
expect_rc "--root without a directory exits 2" 2 run --root
expect_rc "--nvidia --write exits 2" 2 run --nvidia --write --root "${tmp}/never"
check "--nvidia prints one word" test "$(run --nvidia)" = 580
[ ! -e "${tmp}/never" ] || { echo "FAIL --nvidia --write touched the root"; fail=1; }

# a) fresh root
r=${tmp}/a
out=$(run --write --root "${r}")
check "write a: make.conf is a file with one block" test -f "${r}/etc/portage/make.conf" -a "$(count '^VIDEO_CARDS="nvidia"$' "${r}/etc/portage/make.conf")" = 1
check "write a: the block starts at the header" test "$(head -n1 "${r}/etc/portage/make.conf")" = "$(run | head -n1)"
check "write a: package.mask is a directory with the 580 atom" grep -qxF '>=x11-drivers/nvidia-drivers-581' "${r}/etc/portage/profile/package.mask/pentoo-video-cards"
check "write a: the mask file has the header" test "$(head -n1 "${r}/etc/portage/profile/package.mask/pentoo-video-cards")" = "# added by pentoo-video-cards"
check "write a: the summary names both files" test "$(grep -c "${r}/etc/portage" <<< "${out}")" = 2

# b) package.mask is a file with other content
r=${tmp}/b
mkdir -p "${r}/etc/portage/profile"
printf '# mine\n>=app-misc/foo-1\n' > "${r}/etc/portage/profile/package.mask"
cp "${r}/etc/portage/profile/package.mask" "${tmp}/b.orig"
run --write --root "${r}" > /dev/null
check "write b: other content is kept and the pair appended" test "$(cat "${r}/etc/portage/profile/package.mask")" = "$(cat "${tmp}/b.orig"; printf '# added by pentoo-video-cards\n>=x11-drivers/nvidia-drivers-581')"
sum1=$(tree_sum "${r}")
run --write --root "${r}" > /dev/null
check "write b: a second run changes nothing" test "${sum1}" = "$(tree_sum "${r}")"

# c) package.mask is a directory
r=${tmp}/c
mkdir -p "${r}/etc/portage/profile/package.mask"
echo '>=app-misc/bar-2' > "${r}/etc/portage/profile/package.mask/10-mine"
run --write --root "${r}" > /dev/null
check "write c: the other file is untouched" test "$(cat "${r}/etc/portage/profile/package.mask/10-mine")" = '>=app-misc/bar-2'
check "write c: pentoo-video-cards has the atom" grep -qxF '>=x11-drivers/nvidia-drivers-581' "${r}/etc/portage/profile/package.mask/pentoo-video-cards"

# d) make.conf is a directory with a stray VIDEO_CARDS in another file
r=${tmp}/d
mkdir -p "${r}/etc/portage/make.conf"
printf 'USE="x"\nVIDEO_CARDS="stray"\n' > "${r}/etc/portage/make.conf/10-mine"
run --write --root "${r}" > /dev/null
check "write d: the block is in make.conf/pentoo-video-cards" grep -qx 'VIDEO_CARDS="nvidia"' "${r}/etc/portage/make.conf/pentoo-video-cards"
check "write d: the stray line is commented out" test "$(cat "${r}/etc/portage/make.conf/10-mine")" = 'USE="x"
# commented out by pentoo-video-cards:
#VIDEO_CARDS="stray"'
check "write d: exactly one uncommented VIDEO_CARDS in the directory" test "$(cat "${r}"/etc/portage/make.conf/* | grep -c '^[[:space:]]*VIDEO_CARDS=')" = 1
sum1=$(tree_sum "${r}")
run --write --root "${r}" > /dev/null
check "write d: a second run changes nothing" test "${sum1}" = "$(tree_sum "${r}")"

# e) a stray line in a make.conf file, then replacing the block in place
r=${tmp}/e
mkdir -p "${r}/etc/portage"
printf 'CFLAGS="-O2"\n  VIDEO_CARDS="x"\nMAKEOPTS="-j4"\n' > "${r}/etc/portage/make.conf"
chmod 600 "${r}/etc/portage/make.conf"
run --write --root "${r}" > /dev/null
check "write e: the stray line is commented out, the rest unchanged" test "$(head -n4 "${r}/etc/portage/make.conf")" = 'CFLAGS="-O2"
# commented out by pentoo-video-cards:
#  VIDEO_CARDS="x"
MAKEOPTS="-j4"'
check "write e: the block follows after a blank line" test "$(sed -n 5,6p "${r}/etc/portage/make.conf")" = "
$(run | head -n1)"
check "write e: the file mode is kept" test "$(stat -c %a "${r}/etc/portage/make.conf")" = 600
sum1=$(tree_sum "${r}")
run --write --root "${r}" > /dev/null
check "write e: a second run changes nothing" test "${sum1}" = "$(tree_sum "${r}")"
printf 'LAST="1"\n' >> "${r}/etc/portage/make.conf"
sys=${tmp}/intel run --write --root "${r}" > /dev/null
check "write e: the block is replaced in place" test "$(grep -c '^VIDEO_CARDS=' "${r}/etc/portage/make.conf")" = 1 -a "$(grep -c 'commented out by' "${r}/etc/portage/make.conf")" = 1 -a "$(tail -n1 "${r}/etc/portage/make.conf")" = 'LAST="1"' -a "$(grep '^VIDEO_CARDS=' "${r}/etc/portage/make.conf")" = 'VIDEO_CARDS="intel"'

# g) the Pascal mask goes away with an Ampere-only sysfs
sys=${tmp}/ampere
run --write --root "${tmp}/a" > /dev/null
check "write g: the dir-form mask file is removed" test ! -e "${tmp}/a/etc/portage/profile/package.mask/pentoo-video-cards"
check "write g: the make.conf block is updated" grep -qx 'VIDEO_CARDS="nvidia"' "${tmp}/a/etc/portage/make.conf"
run --write --root "${tmp}/b" > /dev/null
check "write g: the file-form pair is removed, the rest kept" cmp -s "${tmp}/b/etc/portage/profile/package.mask" "${tmp}/b.orig"
r=${tmp}/g
run --write --root "${r}" > /dev/null
check "write g: no masks creates no package.mask" test ! -e "${r}/etc/portage/profile"

# h) default output on a root with a stray line
r=${tmp}/h
mkdir -p "${r}/etc/portage"
printf 'VIDEO_CARDS="x"\n' > "${r}/etc/portage/make.conf"
sys=${tmp}/pascal
out=$(run --root "${r}")
check "default h: the comment says the line will be commented out" grep -q '^#.*will be commented out' <<< "${out}"
check "default h: one VIDEO_CARDS line, no other non-comment lines" test "$(grep -c '^VIDEO_CARDS=' <<< "${out}")" = 1 -a "$(grep -vc -e '^#' -e '^VIDEO_CARDS=' <<< "${out}")" = 0
check "default h: nothing was written" test "$(cat "${r}/etc/portage/make.conf")" = 'VIDEO_CARDS="x"'
out=$(run --root "${tmp}/never")
check "default h: no comment without a stray line" test "$(grep -c 'will be commented out' <<< "${out}")" = 0

if [ "${n}" = 0 ]; then
	echo "FAIL no cases read"
	fail=1
fi
[ "${fail}" = 0 ] && echo "all ${n} cases passed"
exit "${fail}"
