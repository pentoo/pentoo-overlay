# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

DESCRIPTION="P25, D-STAR, DMR, NXDN, YSF and TETRA vocoder library, successor to mbelib"
HOMEPAGE="https://github.com/arancormonk/mbelib-neo"

if [[ ${PV} == 9999 ]]; then
	inherit git-r3
	EGIT_REPO_URI="https://github.com/arancormonk/mbelib-neo.git"
else
	SRC_URI="https://github.com/arancormonk/mbelib-neo/releases/download/v${PV}/${P}-source.tar.gz"
	S="${WORKDIR}/${P}-source"
	KEYWORDS="~amd64"
fi

LICENSE="GPL-2+ ISC BSD"
SLOT="0/2"
IUSE="test"
RESTRICT="!test? ( test )"

# Upstream's check of its own CMake rules: nested configures for other targets,
# compilers and generators, not a test of the library
CMAKE_SKIP_TESTS=( test_build_configuration )

src_unpack() {
	if [[ ${PV} == 9999 ]]; then
		git-r3_src_unpack
		local pffft=$(sed -n 's/^PFFFT_SHA=//p' "${S}"/tools/ci-dependency-pins.env)
		[[ -n ${pffft} ]] || die "no PFFFT_SHA pin"
		git-r3_fetch https://github.com/arancormonk/pffft-neo.git "${pffft}"
		git-r3_checkout https://github.com/arancormonk/pffft-neo.git "${WORKDIR}"/pffft-neo
	else
		default
	fi
}

src_configure() {
	local mycmakeargs=(
		-DMBELIB_BUILD_TESTS=$(usex test)
		-DMBELIB_BUILD_EXAMPLES=OFF
		-DMBELIB_WARNINGS_AS_ERRORS=OFF
		-DMBELIB_ENABLE_NATIVE=OFF
		-DMBELIB_ENABLE_HARDENING=OFF
		-DFETCHCONTENT_FULLY_DISCONNECTED=ON
	)
	[[ ${PV} == 9999 ]] && mycmakeargs+=( -DFETCHCONTENT_SOURCE_DIR_MBELIB_PFFFT="${WORKDIR}"/pffft-neo )
	cmake_src_configure
}

src_install() {
	cmake_src_install
	# dsd-neo's configure reads these notices and refuses to build without them
	docompress -x /usr/share/doc/${PF}
}
