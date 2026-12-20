# Copyright 2022 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} pypy3 )
PYPI_NO_NORMALIZE=1
PYPI_PN="opensearch-py"
inherit distutils-r1 pypi

DESCRIPTION="Python low-level client for OpenSearch"
HOMEPAGE="
		https://pypi.org/project/opensearch-py
		https://github.com/opensearch-project/opensearch-py
"

LICENSE="Apache-2.0"
SLOT="0"
KEYWORDS="~amd64 ~x86"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

BDEPEND="
	>=dev-python/pbr-1.9.0[${PYTHON_USEDEP}]
	>=dev-python/setuptools-17.1.0[${PYTHON_USEDEP}]
"
DEPEND="
	${PYTHON_DEPS}
	>=dev-python/urllib3-1.21.1[${PYTHON_USEDEP}]
	dev-python/certifi[${PYTHON_USEDEP}]
	>=dev-python/requests-2.4.0[${PYTHON_USEDEP}]
"
RDEPEND="${DEPEND}"

# This is a client package; the upstream tests require a local server installation and are
# therefore not included in this ebuild. For tests, we also would require
#	test? (
#		=dev-python/requests-2*
#		dev-python/coverage
#		dev-python/mock
#		dev-python/pyyaml
#		dev-python/pytest
#		dev-python/pytest-cov
#		dev-python/botocore
#	)
