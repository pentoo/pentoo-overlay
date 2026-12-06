# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )
PYPI_VERIFY_REPO=https://github.com/doronz88/apple-symbols

inherit distutils-r1 pypi

DESCRIPTION="Symbolicate addresses of Apple devices"
HOMEPAGE="
	https://pypi.org/project/apple-symbols/
"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

RDEPEND="
	>=dev-python/bytestruct-0.2.0[${PYTHON_USEDEP}]
"

EPYTEST_PLUGINS=()
EPYTEST_DESELECT=(
	# requires symbolicator_server which is not packaged
	tests/test_remote.py
)
distutils_enable_tests pytest
