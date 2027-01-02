# Copyright 2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )
# no sdist on PyPI
GITHUB_REPOSITORY="whitequark/python-itanium_demangler"

inherit distutils-r1 github-archive

DESCRIPTION="Pure Python parser for mangled itanium symbols"

LICENSE="0BSD"
SLOT="0"
KEYWORDS="amd64 ~arm64 ~x86"

EPYTEST_PLUGINS=()
distutils_enable_tests pytest

python_test() {
	epytest tests/test.py
}
