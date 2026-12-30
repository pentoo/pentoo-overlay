# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )

inherit distutils-r1 pypi

DESCRIPTION="Active Directory certificate enumeration and attack tool"
HOMEPAGE="https://github.com/0x0Trace/Certihound"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

IUSE="kerberos"

RDEPEND="
	>=dev-python/ldap3-2.9.1[${PYTHON_USEDEP}]
	>=dev-python/impacket-0.11.0[${PYTHON_USEDEP}]
	>=dev-python/cryptography-41.0.0[${PYTHON_USEDEP}]
	>=dev-python/pydantic-2.0[${PYTHON_USEDEP}]
	>=dev-python/click-8.1.0[${PYTHON_USEDEP}]
	>=dev-python/rich-13.0.0[${PYTHON_USEDEP}]
	kerberos? ( dev-python/gssapi[${PYTHON_USEDEP}] )
"
DEPEND="${RDEPEND}"

RESTRICT="test"
