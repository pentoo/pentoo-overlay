# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )

PYPI_NO_NORMALIZE=1
PYPI_PN="Flask-Restless"
inherit distutils-r1 pypi

DESCRIPTION="A Flask extension for easy ReSTful API generation"
HOMEPAGE="https://github.com/jfinkels/flask-restless"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~x86"

RDEPEND="${PYTHON_DEPS}
	>=dev-python/flask-0.10[${PYTHON_USEDEP}]
	>=dev-python/sqlalchemy-0.8[${PYTHON_USEDEP}]
	>dev-python/python-dateutil-2.2-r9999[${PYTHON_USEDEP}]
	>=dev-python/mimerender-0.5.2[${PYTHON_USEDEP}]
	"
DEPEND="${RDEPEND}
	dev-python/setuptools[${PYTHON_USEDEP}]"
