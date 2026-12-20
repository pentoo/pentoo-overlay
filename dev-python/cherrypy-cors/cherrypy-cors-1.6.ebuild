# Copyright 1999-2021 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )

PYPI_NO_NORMALIZE=1
inherit distutils-r1 pypi

DESCRIPTION="CORS handling as a cherrypy tool"
HOMEPAGE="https://github.com/yougov/cherrypy-cors"

LICENSE="MIT"
SLOT="0"
KEYWORDS="amd64 ~arm64 x86"
IUSE="test"
RESTRICT="test"

RDEPEND=">=dev-python/cherrypy-3[${PYTHON_USEDEP}]
	>=dev-python/httpagentparser-1.5[${PYTHON_USEDEP}]"

DEPEND="${RDEPEND}"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"
