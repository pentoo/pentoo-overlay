# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Pentoo database attack meta ebuild"
HOMEPAGE="https://www.pentoo.org"
S="${WORKDIR}"

LICENSE="GPL-3"
SLOT="0"
KEYWORDS="~amd64 ~x86"

PDEPEND="
	dev-db/sqlmap
	dev-db/sqlitebrowser
"
