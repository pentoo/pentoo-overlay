# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=flit
PYTHON_COMPAT=( python3_{12..14} )
PYPI_PN="wim_nxc"

inherit distutils-r1 pypi

DESCRIPTION="WIM file parsing library for NetExec"
HOMEPAGE="https://github.com/Pennyw0rth/wim-nxc"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

RESTRICT="test"
