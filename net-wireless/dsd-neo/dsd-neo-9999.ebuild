# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

DESCRIPTION="Digital voice decoder for DMR, P25, NXDN, D-STAR, YSF, M17, TETRA and more"
HOMEPAGE="https://github.com/arancormonk/dsd-neo"

if [[ ${PV} == 9999 ]]; then
	inherit git-r3
	EGIT_REPO_URI="https://github.com/arancormonk/dsd-neo.git"
	MBELIB_DEP=">=media-libs/mbelib-neo-2.6.16:="
else
	# PFFFT_SHA and TETRA_CRYPTO_SHA from the release's tools/ci-dependency-pins.env
	PFFFT_COMMIT="fd97fd6368c3fbf392b27671140aee0c95d9f587"
	TETRA_CRYPTO_COMMIT="defed030f6155ac70ff5d8bea97b348cb92ee1f6"
	SRC_URI="
		https://github.com/arancormonk/dsd-neo/archive/refs/tags/v${PV}.tar.gz -> ${P}.gh.tar.gz
		https://github.com/arancormonk/pffft-neo/archive/${PFFFT_COMMIT}.tar.gz
			-> pffft-neo-${PFFFT_COMMIT}.gh.tar.gz
		https://github.com/MidnightBlueLabs/TETRA_crypto/archive/${TETRA_CRYPTO_COMMIT}.tar.gz
			-> TETRA_crypto-${TETRA_CRYPTO_COMMIT}.gh.tar.gz
	"
	# the mbelib-neo release the tag pins as MBELIB_NEO_SHA
	MBELIB_DEP="~media-libs/mbelib-neo-2.6.15:="
	KEYWORDS="~amd64"
fi

LICENSE="GPL-3+ Apache-2.0 BSD GPL-2+ ISC LGPL-2.1+ MIT Unlicense"
SLOT="0"
IUSE="airspy +codec2 +curl +expat portaudio +pulseaudio +rtlsdr +soapysdr test"
REQUIRED_USE="?? ( portaudio pulseaudio )"
RESTRICT="!test? ( test )"

# these check upstream's git hook scripts and need a git checkout
CMAKE_SKIP_TESTS=(
	TOOLS_CI_CHANGED_FILES_PATHS
	TOOLS_PRE_PUSH_PATHS
	TOOLS_PUSH_CHANGED_FILES
)

DEPEND="
	dev-libs/openssl:=
	${MBELIB_DEP}
	media-libs/libsndfile
	sys-libs/ncurses:=
	airspy? ( net-wireless/airspy )
	codec2? ( media-libs/codec2:= )
	curl? ( net-misc/curl )
	expat? ( dev-libs/expat )
	portaudio? ( media-libs/portaudio )
	pulseaudio? ( media-libs/libpulse )
	rtlsdr? (
		net-wireless/rtl-sdr
		virtual/libusb:1
	)
	soapysdr? ( net-wireless/soapysdr:= )
"
RDEPEND="${DEPEND}"

src_unpack() {
	if [[ ${PV} == 9999 ]]; then
		git-r3_src_unpack
		PFFFT_COMMIT=$(sed -n 's/^PFFFT_SHA=//p' "${S}"/tools/ci-dependency-pins.env)
		TETRA_CRYPTO_COMMIT=$(sed -n 's/^TETRA_CRYPTO_SHA=//p' "${S}"/tools/ci-dependency-pins.env)
		[[ -n ${PFFFT_COMMIT} && -n ${TETRA_CRYPTO_COMMIT} ]] || die "missing dependency pins"
		git-r3_fetch https://github.com/arancormonk/pffft-neo.git "${PFFFT_COMMIT}"
		git-r3_checkout https://github.com/arancormonk/pffft-neo.git "${WORKDIR}"/pffft-neo-${PFFFT_COMMIT}
		git-r3_fetch https://github.com/MidnightBlueLabs/TETRA_crypto.git "${TETRA_CRYPTO_COMMIT}"
		git-r3_checkout https://github.com/MidnightBlueLabs/TETRA_crypto.git \
			"${WORKDIR}"/TETRA_crypto-${TETRA_CRYPTO_COMMIT}
	else
		default
	fi
}

src_configure() {
	local mbelib=$(best_version -d media-libs/mbelib-neo)
	local audio=none
	use pulseaudio && audio=pulse
	use portaudio && audio=portaudio
	local mycmakeargs=(
		-DBUILD_TESTING=$(usex test)
		-DDSD_WARNINGS_AS_ERRORS=OFF
		-DDSD_ENABLE_NATIVE=OFF
		-DDSD_ENABLE_HARDENING=OFF
		-DDSD_ENABLE_QT_UI=OFF
		-DDSD_ENABLE_TERMINAL_UI=ON
		-DDSD_AUDIO_BACKEND=${audio}
		-DDSD_ENABLE_AIRSPY=$(usex airspy)
		-DDSD_REQUIRE_AIRSPY=$(usex airspy)
		-DDSD_ENABLE_RTLSDR=$(usex rtlsdr)
		-DDSD_REQUIRE_RTLSDR=$(usex rtlsdr)
		-DDSD_ENABLE_SOAPYSDR=$(usex soapysdr)
		-DDSD_REQUIRE_SOAPYSDR=$(usex soapysdr)
		-DDSD_REQUIRE_CODEC2=$(usex codec2)
		$(cmake_use_find_package codec2 CODEC2)
		-DDSD_REQUIRE_CURL=$(usex curl)
		$(cmake_use_find_package curl CURL)
		-DDSD_REQUIRE_EXPAT=$(usex expat)
		$(cmake_use_find_package expat EXPAT)
		-DDSD_MBELIB_NOTICE_DIR="${ESYSROOT}/usr/share/doc/${mbelib#*/}"
		-DFETCHCONTENT_FULLY_DISCONNECTED=ON
		-DFETCHCONTENT_SOURCE_DIR_DSD_PFFFT="${WORKDIR}"/pffft-neo-${PFFFT_COMMIT}
		-DFETCHCONTENT_SOURCE_DIR_DSD_TETRA_CRYPTO="${WORKDIR}"/TETRA_crypto-${TETRA_CRYPTO_COMMIT}
	)
	cmake_src_configure
}
