# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=hatchling
PYTHON_COMPAT=( python3_{12..14} )

inherit distutils-r1 pypi

DESCRIPTION="A Python library/CLI tool for parsing Apple's Image4 format"
HOMEPAGE="https://github.com/m1stadev/PyIMG4"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"
IUSE="examples"
# tests idle under portage and test dep remotezip conflicts with remotezip2
RESTRICT="test"

RDEPEND="
	>=dev-python/asn1-3.0.0[${PYTHON_USEDEP}]
	>=dev-python/click-8.1.7[${PYTHON_USEDEP}]
	>=dev-python/lzfse-0.4.2[${PYTHON_USEDEP}]
	>=dev-python/pycryptodome-3.18.0[${PYTHON_USEDEP}]
	>=dev-python/pylzss-0.3.9[${PYTHON_USEDEP}]
"

BDEPEND="${RDEPEND}"

# asn1 3.x compatibility, simplified from https://github.com/m1stadev/PyIMG4/pull/63
PATCHES=( "${FILESDIR}/${PN}-0.8.9-asn1-3.patch" )

python_install_all() {
	if use examples; then
		dodoc -r examples
		docompress -x /usr/share/doc/${PF}/examples
	fi
	distutils-r1_python_install_all
}
