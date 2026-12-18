# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="dracut modules for Pentoo installs"
HOMEPAGE="https://github.com/pentoo/pentoo-overlay/tree/master/sys-kernel/pentoo-dracut"
S="${WORKDIR}"

LICENSE="GPL-2"
SLOT="0"
KEYWORDS="~amd64 ~x86"

RDEPEND="
	app-crypt/gnupg
	sys-kernel/dracut
"

src_install() {
	exeinto /usr/lib/dracut/modules.d/90pentoo-genkernel-crypt
	doexe "${FILESDIR}"/90pentoo-genkernel-crypt/*.sh
}
