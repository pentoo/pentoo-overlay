# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

MY_PN="kaleido"

DESCRIPTION="Static image export for web-based visualization libraries"
HOMEPAGE="https://github.com/plotly/Kaleido"
SRC_URI="
	amd64? (
		https://github.com/plotly/Kaleido/releases/download/v${PV}/kaleido_linux_x64.zip -> ${P}-amd64.zip
	)
	arm64? (
		https://github.com/plotly/Kaleido/releases/download/v${PV}/kaleido_linux_arm64.zip -> ${P}-arm64.zip
	)
"
S="${WORKDIR}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="amd64 ~arm64"
RESTRICT="strip"

BDEPEND="app-arch/unzip"

INSTALLDIR="/opt/kaleido"
QA_PREBUILT="opt/kaleido/.*"
QA_DT_NEEDED="opt/kaleido/.*"

src_install() {
	# application
	insinto ${INSTALLDIR}
	doins -r *

	# binaries
	fperms 755 ${INSTALLDIR}/bin/kaleido ${INSTALLDIR}/kaleido

	newbin - ${MY_PN} <<-EOF
		#!/bin/sh

		cd ${INSTALLDIR}
		./${MY_PN} "\$@"
	EOF

	# default docs
	dodoc README.md
}
