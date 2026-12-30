# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )
PYPI_PN="certipy_nxc"

inherit distutils-r1 pypi

MY_PV="${PV/_p/.post}"
MY_P="${PN}-${MY_PV}"

DESCRIPTION="Tool for abusing Active Directory Certificate Services (NXC fork)"
HOMEPAGE="https://github.com/Pennyw0rth/Certipy"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

RDEPEND="
	>=dev-python/asn1crypto-1.5.1[${PYTHON_USEDEP}]
	>=dev-python/cryptography-42.0.8[${PYTHON_USEDEP}]
	>=dev-python/impacket-0.13.0[${PYTHON_USEDEP}]
	>=dev-python/ldap3-2.9.1[${PYTHON_USEDEP}]
	>=dev-python/pyasn1-0.6.1[${PYTHON_USEDEP}]
	>=dev-python/dnspython-2.7.0[${PYTHON_USEDEP}]
	>=dev-python/requests-2.32.3[${PYTHON_USEDEP}]
	dev-python/pycryptodome[${PYTHON_USEDEP}]
	>=dev-python/beautifulsoup4-4.13.4[${PYTHON_USEDEP}]
	>=dev-python/httpx-0.28.1[${PYTHON_USEDEP}]
	>=dev-python/argcomplete-3.6.2[${PYTHON_USEDEP}]
"
DEPEND="${RDEPEND}"

RESTRICT="test"

python_prepare_all() {
	sed -i \
		-e 's#Cryptodome\.#Crypto.#g' \
		-e "s#'Cryptodome'#'Crypto'#g" \
		-e 's#"Cryptodome"#"Crypto"#g' \
		$(grep -rl --color=never 'Cryptodome' .) || die
	distutils-r1_python_prepare_all
}
