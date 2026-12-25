#!/bin/bash
# Test scripts/qa/check-binpkg-restricted against a throwaway repo named pentoo
# and profiles of its own.  It must report a package that builds kernel modules
# and is missing from PENTOO_BINPKG_RESTRICTED (in the repo, or pulled in by
# pentoo/pentoo only through a USE conditional or another metapackage), report
# optional modules only when the profile enables them, accept bare names and
# category wildcards, ignore other packages, and report a profile whose
# EMERGE_DEFAULT_OPTS loses the list.  Runs as root inside a gentoo/stage3
# container, so it refuses to run anywhere else.  From the repository root on
# the host:
#
#   docker create --name portage gentoo/portage
#   docker run --rm --volumes-from portage -v "$PWD":/src:ro -w /src gentoo/stage3 scripts/qa/test-check-binpkg-restricted.sh
#
# Remove the portage volume container afterwards with: docker rm -v portage
# shellcheck disable=SC2329 # functions called through check
set -u

if [ ! -e /.dockerenv ] && [ "${BINPKG_RESTRICTED_TEST_ALLOW:-}" != yes ]; then
	echo "refusing to run outside a container (set BINPKG_RESTRICTED_TEST_ALLOW=yes to override)" >&2
	exit 2
fi
if [ "$(id -u)" != 0 ]; then
	echo "must run as root" >&2
	exit 2
fi

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
script=${src}/scripts/qa/check-binpkg-restricted
work=$(mktemp -d)
chmod 755 "${work}"
export FEATURES="-ipc-sandbox -network-sandbox -pid-sandbox"
trap 'rm -rf "${work}" /etc/portage/repos.conf/pentoo-test.conf' EXIT
failed=0

check() {
	local name=$1
	shift
	if "$@"; then
		echo "ok   ${name}"
	else
		echo "FAIL ${name}"
		failed=1
	fi
}

repo=${work}/repo
ebuild() {
	local cpv=$1 body=$2 cp=${1%-*}
	mkdir -p "${repo}/${cp}"
	printf 'EAPI=8\n%s\nDESCRIPTION="test"\nHOMEPAGE="https://www.pentoo.org"\nLICENSE="GPL-2"\nSLOT="0"\nKEYWORDS="amd64"\n' "${body}" > "${repo}/${cp}/${cpv#*/}.ebuild"
}
profile() {
	local name=$1 list=$2 extra=${3:-}
	mkdir -p "${repo}/profiles/test/${name}"
	echo 'gentoo:default/linux/amd64/23.0' > "${repo}/profiles/test/${name}/parent"
	cat > "${repo}/profiles/test/${name}/make.defaults" <<-EOF
		PENTOO_BINPKG_RESTRICTED="${list}"
		PENTOO_QUOTE="'"
		EMERGE_DEFAULT_OPTS="\${EMERGE_DEFAULT_OPTS} --binpkg-respect-use=y"
		EMERGE_DEFAULT_OPTS="\${EMERGE_DEFAULT_OPTS} --buildpkg-exclude \${PENTOO_QUOTE}\${PENTOO_BINPKG_RESTRICTED}\${PENTOO_QUOTE} --usepkg-exclude \${PENTOO_QUOTE}\${PENTOO_BINPKG_RESTRICTED}\${PENTOO_QUOTE}"
		${extra}
	EOF
}

mkdir -p "${repo}/metadata" "${repo}/profiles"
printf 'masters = gentoo\nthin-manifests = true\nprofile-formats = portage-2\n' > "${repo}/metadata/layout.conf"
echo pentoo > "${repo}/profiles/repo_name"
printf '%s\n' app-misc pentoo sys-kernel test-wild > "${repo}/profiles/categories"
ebuild sys-kernel/unlisted-mod-1 'inherit linux-mod-r1'
ebuild sys-kernel/listed-mod-1 'inherit linux-mod-r1'
ebuild test-wild/wild-mod-1 'inherit linux-mod-r1'
ebuild sys-kernel/optional-mod-1 "$(printf 'MODULES_OPTIONAL_IUSE=modules\ninherit linux-mod-r1')"
ebuild app-misc/plain-1 ''
ebuild pentoo/pentoo-1 "$(printf 'IUSE="foo"\nPDEPEND="foo? ( sys-power/acpi_call ) pentoo/sub"')"
ebuild pentoo/sub-1 'RDEPEND="sys-fs/zfs-kmod"'

all="sys-kernel/unlisted-mod listed-mod test-wild/* sys-kernel/optional-mod sys-power/acpi_call sys-fs/zfs-kmod"
profile good "${all}"
profile missing "listed-mod test-wild/*"
profile reset "${all}" 'EMERGE_DEFAULT_OPTS="--quiet-build"'
profile optional "listed-mod test-wild/*"
echo 'sys-kernel/optional-mod modules' > "${repo}/profiles/test/optional/package.use"

mkdir -p /etc/portage/repos.conf
printf '[pentoo]\nlocation = %s\n' "${repo}" > /etc/portage/repos.conf/pentoo-test.conf

run() {
	"${script}" --profile "${repo}/profiles/test/$1" > "${work}/$1.out" 2>&1
	echo "${?}" > "${work}/$1.rc"
	sed "s/^/    $1: /" "${work}/$1.out"
}
for p in good missing reset optional; do
	run "${p}"
done
ebuild app-misc/broken-1 'inherit linux-mod-r1 no-such-eclass'
cp -a "${repo}/profiles/test/good" "${repo}/profiles/test/broken"
run broken
rc_is() {
	test "$(cat "${work}/$1.rc")" = "$2"
}
reported() {
	grep -q "^FAIL: .* $2 (.*) builds kernel modules" "${work}/$1.out"
}
not_reported() {
	! grep -q " $2 " "${work}/$1.out"
}
reported_opt() {
	grep -q "^FAIL: .*EMERGE_DEFAULT_OPTS does not pass .* to $2 " "${work}/$1.out"
}

check "a profile listing every module package passes" rc_is good 0
check "a profile missing some fails" rc_is missing 1
check "it reports a module package in the repo" reported missing sys-kernel/unlisted-mod
check "it reports one pulled in only through a USE conditional" reported missing sys-power/acpi_call
check "it reports one pulled in through another metapackage" reported missing sys-fs/zfs-kmod
check "a bare name matches the package" not_reported missing sys-kernel/listed-mod
check "a category wildcard matches the package" not_reported missing test-wild/wild-mod
check "it ignores packages that build no modules" not_reported missing app-misc/plain
check "it ignores optional modules the profile leaves off" not_reported missing sys-kernel/optional-mod
check "it reports optional modules the profile turns on" reported optional sys-kernel/optional-mod
check "an ebuild whose metadata it can't read fails the check" rc_is broken 1
check "it reports that ebuild" grep -q "^FAIL: app-misc/broken/broken-1.ebuild: can't read the metadata" "${work}/broken.out"
check "a profile that resets EMERGE_DEFAULT_OPTS fails" rc_is reset 1
check "it reports the list missing from --buildpkg-exclude" reported_opt reset --buildpkg-exclude
check "it reports the list missing from --usepkg-exclude" reported_opt reset --usepkg-exclude
exit "${failed}"
