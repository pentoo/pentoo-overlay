# Copyright 2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=hatchling
PYTHON_COMPAT=( python3_{12..14} )
GITHUB_REPOSITORY="derv82/wifit3"

inherit distutils-r1 github-archive

DESCRIPTION="Standalone USB Wi-Fi auditor"
LICENSE="GPL-2"
SLOT="0"
KEYWORDS="amd64 ~arm64"

RDEPEND="
	dev-libs/libusb
	>=dev-python/platformdirs-1[${PYTHON_USEDEP}]
	>=dev-python/pyusb-1.3.1[${PYTHON_USEDEP}]
	>=dev-python/rich-14.2.0[${PYTHON_USEDEP}]
	>=dev-python/textual-8.2.8[${PYTHON_USEDEP}]
"
DEPEND="${RDEPEND}"

RESTRICT="test"
