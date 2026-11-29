# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..15} )

inherit distutils-r1 optfeature pypi

DESCRIPTION="Neo4j Bolt driver for Python"
HOMEPAGE="https://github.com/neo4j/neo4j-python-driver"

LICENSE="Apache-2.0"
SLOT="0"
KEYWORDS="amd64 arm64 x86"

RDEPEND="dev-python/pytz[${PYTHON_USEDEP}]"

pkg_postinst() {
	optfeature "numpy arrays" "<dev-python/numpy-3.0.0"
	optfeature "pandas DataFrames" "<dev-python/pandas-4.0.0 <dev-python/numpy-3.0.0"
	optfeature "pyarrow arrays" "<dev-python/pyarrow-27.0.0"
	optfeature "the HTTP Query API" "dev-python/aiohttp <dev-python/urllib3-3.0.0"
}
