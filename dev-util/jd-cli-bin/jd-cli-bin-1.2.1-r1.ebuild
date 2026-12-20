# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Command line Java Decompiler"
HOMEPAGE="https://github.com/kwart/jd-cli"
SRC_URI="https://repo1.maven.org/maven2/com/github/kwart/jd/jd-cli/${PV}/jd-cli-${PV}.jar"
S="${WORKDIR}"

LICENSE="GPL-3"
SLOT="0"
KEYWORDS="amd64 x86"

RDEPEND="
	|| ( virtual/jre virtual/jdk )
	!dev-util/jd-cli
"

src_unpack() {
	cp -L "${DISTDIR}/${A}" "${S}/jd-cli.jar" || die
}

src_install() {
	insinto /opt/jd-cli
	doins jd-cli.jar
	exeinto /opt/jd-cli
	doexe "${FILESDIR}"/jd-cli
	dosym -r /opt/jd-cli/jd-cli /usr/bin/jd-cli
}
