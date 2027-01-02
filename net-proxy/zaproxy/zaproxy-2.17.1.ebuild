# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit java-pkg-2

# Workaround to sava zap ext under different filename
# https://github.com/zaproxy/zap-extensions/releases/tag/2.7
# https://raw.githubusercontent.com/zaproxy/zap-admin/master/ZapVersions-2.17.xml (search: "<addon_")

# https://github.com/zaproxy/zap-extensions/releases/download/selenium-v15.0.0/selenium-release-15.0.0.zap
ZAP_EXTENSIONS_URI="https://github.com/zaproxy/zap-extensions/releases/download"

#https://www.zaproxy.org/docs/statistics/top-addons-last-month/

declare -a PLUGINS
PLUGINS+=("accessControl;alpha;13")
PLUGINS+=("alertFilters;release;29")
PLUGINS+=("ascanrules;release;85")
PLUGINS+=("authhelper;beta;0.46.0")
PLUGINS+=("automation;beta;0.63.0")
PLUGINS+=("bruteforce;beta;21")
PLUGINS+=("callhome;release;0.23.0")
PLUGINS+=("client;alpha;0.37.0")
PLUGINS+=("commonlib;release;1.46.0")
PLUGINS+=("custompayloads;release;0.16.0")
PLUGINS+=("database;alpha;0.10.0")
PLUGINS+=("diff;beta;18")
PLUGINS+=("exim;beta;0.23.0")
PLUGINS+=("formhandler;beta;6.9.0")
PLUGINS+=("fuzz;beta;13.17.0")
PLUGINS+=("graaljs;alpha;0.15.0")
PLUGINS+=("graphql;alpha;0.36.0")
PLUGINS+=("insights;alpha;0.7.0")
PLUGINS+=("network;beta;0.34.0")
PLUGINS+=("oast;beta;0.27.0")
PLUGINS+=("openapi;beta;59")
PLUGINS+=("postman;alpha;0.11.0")
PLUGINS+=("pscanrules;release;81")
PLUGINS+=("quickstart;release;60")
PLUGINS+=("replacer;release;22")
PLUGINS+=("reports;release;0.47.0")
PLUGINS+=("requester;beta;7.10.0")
PLUGINS+=("retire;release;0.71.0")
PLUGINS+=("scripts;release;45.20.0")
PLUGINS+=("selenium;release;15.63.0")
PLUGINS+=("soap;beta;33")
PLUGINS+=("spider;release;0.21.0")
PLUGINS+=("spiderAjax;release;23.33.0")
PLUGINS+=("sqliplugin;beta;17")
PLUGINS+=("wappalyzer;release;21.60.0")
PLUGINS+=("webdriverlinux;release;239")
PLUGINS+=("websocket;release;38")
PLUGINS+=("zest;beta;48.14.0")

for i in "${PLUGINS[@]}"
do
	declare -a arr
	arr=(${i//;/ })
	PL_URL="${PL_URL} ${ZAP_EXTENSIONS_URI}/${arr[0]}-v${arr[2]}/${arr[0]}-${arr[1]}-${arr[2]}.zap -> ${PN}-${arr[0]}-${arr[1]}-${arr[2]}.zap"
done

DESCRIPTION="The OWASP Zed Attack Proxy for finding vulnerabilities in web applications"
HOMEPAGE="https://github.com/zaproxy/zaproxy"
#SRC_URI="https://github.com/zaproxy/zaproxy/releases/download/v2.8.0/ZAP_${PV}_Core.zip
SRC_URI="https://github.com/zaproxy/zaproxy/releases/download/v${PV}/ZAP_${PV}_Linux.tar.gz
		plugins? ( $PL_URL ) "

S="${WORKDIR}/ZAP_${PV}"
LICENSE="Apache-2.0"
SLOT="0"
KEYWORDS="amd64 x86"
IUSE="+plugins"

#java-pkg-2 sets java based on RDEPEND so the java slot in rdepend is used to build
RDEPEND="|| ( >=virtual/jre-17:* >=virtual/jdk-17:* )"

src_prepare() {
	if use plugins ; then
		for i in "${PLUGINS[@]}"
		do
			arr=(${i//;/ })
			rm -f "${S}"/plugin/"${arr[0]}"-*.zap
			cp "${DISTDIR}/${PN}-${arr[0]}-${arr[1]}-${arr[2]}.zap" "${S}"/plugin/${arr[0]}-${arr[1]}-${arr[2]}.zap || die "failed to copy"
		done
	fi
	#use external tool
#	rm -r "${S}"/fuzzers/fuzzdb-1.09 || die "Unable to remove fuzzdb"
	eapply_user
}

src_install() {
	dodir /opt/"${PN}"
	insinto /opt/"${PN}"
	doins -r "${S}"/*
	fperms +x /opt/"${PN}"/zap.sh
	dosym -r /opt/"${PN}"/zap.sh /usr/bin/zaproxy
}
