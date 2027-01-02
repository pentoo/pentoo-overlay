# Copyright 2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )

inherit distutils-r1 pypi

DESCRIPTION="A Python stand-in for ipswd's symbol server"
HOMEPAGE="
	https://github.com/netanelc305/symbolicator-server
	https://pypi.org/project/symbolicator-server/
"

LICENSE="MIT"
SLOT="0"
KEYWORDS="amd64 ~arm64"

RDEPEND="
	dev-python/rich[${PYTHON_USEDEP}]
	>=dev-python/typer-0.23.2[${PYTHON_USEDEP}]
"
BDEPEND="
	>=dev-python/setuptools-scm-8[${PYTHON_USEDEP}]
"

EPYTEST_PLUGINS=()
distutils_enable_tests pytest
