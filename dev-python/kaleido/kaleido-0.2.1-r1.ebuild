# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{12..14} )
inherit pypi python-r1

DESCRIPTION="Static image export for web-based visualization libraries"
HOMEPAGE="https://github.com/plotly/Kaleido"
SRC_URI="
	amd64? ( $(pypi_wheel_url --unpack "${PN}" "${PV}" py2.py3 none-manylinux1_x86_64) )
	arm64? ( $(pypi_wheel_url --unpack "${PN}" "${PV}" py2.py3 none-manylinux2014_aarch64) )
"
S="${WORKDIR}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="amd64 ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	dev-util/kaleido-bin
"
BDEPEND="app-arch/unzip"

src_prepare() {
	rm -r ${PN}/executable || die
	default
}

src_install() {
	do_install() {
		python_domodule ${PN}
		python_domodule ${PN}-${PV}.dist-info
		dosym -r /opt/${PN} "$(python_get_sitedir)/${PN}/executable"
	}
	python_foreach_impl do_install
}
