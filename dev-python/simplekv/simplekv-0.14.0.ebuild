# Copyright 1999-2019 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} pypy{,3} )

inherit distutils-r1 pypi

DESCRIPTION="A key-value storage for binary data, support many backends"
HOMEPAGE="https://pypi.org/project/simplekv/ https://github.com/mbr/simplekv"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

BDEPEND="dev-python/setuptools[${PYTHON_USEDEP}]"
