# Copyright 1999-2020 Gentoo Foundation
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=setuptools
PYTHON_COMPAT=( python3_{12..14} )

inherit distutils-r1 pypi

DESCRIPTION="HTTP Request Translator (hrt) translates raw HTTP requests to different scripts"
HOMEPAGE="https://github.com/owtf/http-request-translator/"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~x86"
