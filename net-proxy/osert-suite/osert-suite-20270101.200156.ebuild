# Copyright 2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

# upstream tags are build times, 20270101-200156
MY_PV="${PV/./-}"
GITHUB_REPOSITORY="osert-org/osert-suite"
GITHUB_TAG="${MY_PV}"

inherit desktop github-archive java-pkg-2 optfeature virtualx xdg

DESCRIPTION="Web security testing suite with an intercepting proxy, a Burp Suite alternative"
HOMEPAGE="
	https://osert-org.github.io/osert-suite/
	https://github.com/osert-org/osert-suite
"

# The versions below are pinned upstream in tools/versions, keep them in sync
ZAP_PV="2.17.1"
ZAP_ADDONS=(
	"ascanrulesBeta;beta;68"
	"authhelper;beta;0.44.0"
	"commonlib;release;1.45.0"
	"graphql;alpha;0.35.0"
	"openapi;beta;58"
	"pscanrulesBeta;beta;50"
	"replacer;release;22"
	"scripts;release;45.20.0"
	"selenium;release;15.62.0"
	"soap;beta;32"
	"spiderAjax;release;23.33.0"
	"zest;beta;48.14.0"
)
ANALYSER_PV="1.0.0"
ANALYSER="authorisation-analyser-${ANALYSER_PV}.jar"

SRC_URI+="
	https://github.com/zaproxy/zaproxy/releases/download/v${ZAP_PV}/ZAP_${ZAP_PV}_Core.zip
	https://github.com/osert-org/osert-extensions/releases/download/${ANALYSER%.jar}/${ANALYSER}
"
# same distfile names as net-proxy/zaproxy, which uses some of the same add-ons
for addon in "${ZAP_ADDONS[@]}"; do
	SRC_URI+="
		https://github.com/zaproxy/zap-extensions/releases/download/${addon%%;*}-v${addon##*;}/${addon//;/-}.zap
			-> zaproxy-${addon//;/-}.zap
	"
done
unset addon

# AGPL-3: the suite, Apache-2.0: ZAP and its add-ons, BSD: BouncyCastle,
# MIT: brotli-dec and the SecLists payloads
LICENSE="AGPL-3 Apache-2.0 BSD MIT"
SLOT="0"
KEYWORDS="amd64"
IUSE="+chromedriver test"
RESTRICT="!test? ( test )"

# These are unpacked into the jar at build time
DEPEND="
	dev-java/bcpkix:0
	dev-java/bcprov:0
	dev-java/bcutil:0
	dev-java/brotli-dec:0
	>=virtual/jdk-25:*
"
# needs a JDK at runtime too, scripts are compiled in the application
RDEPEND="
	>=virtual/jdk-25:*
	chromedriver? ( www-apps/chromedriver-bin )
"
BDEPEND="
	app-arch/unzip
	app-arch/zip
"

src_unpack() {
	unpack "${P}.gh.tar.gz" "ZAP_${ZAP_PV}_Core.zip"
}

src_prepare() {
	java-pkg-2_src_prepare

	# use the system libraries instead of the prebuilt ones
	rm lib/*.jar || die

	mv "${WORKDIR}/ZAP_${ZAP_PV}" engine || die

	# The rest of fetch-zap.sh: keep the add-ons the suite drives, add the pinned ones
	local f id keep
	keep="$(sed -n 's/^KEEP="\(.*\)"$/\1/p' fetch-zap.sh)"
	[[ -n ${keep} ]] || die "no add-on list in fetch-zap.sh"
	for f in engine/plugin/*.zap; do
		id="${f##*/}"
		has "${id%%-*}" ${keep} || rm "${f}" || die
	done
	for f in "${ZAP_ADDONS[@]}"; do
		rm -f engine/plugin/"${f%%;*}"-*.zap || die
		cp "${DISTDIR}/zaproxy-${f//;/-}.zap" "engine/plugin/${f//;/-}.zap" || die
	done

	# fetch-extensions.sh
	local sum
	sum="$(sha256sum "${DISTDIR}/${ANALYSER}")" || die
	mkdir bundled || die
	cp "${DISTDIR}/${ANALYSER}" bundled/ || die
	echo "authorisation-analyser ${ANALYSER_PV} ${sum%% *} ${ANALYSER}" > bundled/index.txt || die
}

src_compile() {
	java-pkg_jar-from --build-only --into lib bcpkix,bcprov,bcutil,brotli-dec

	# upstream removes the optional AI features from these two
	local f
	for f in engine/plugin/{authhelper,openapi}-*.zap; do
		java tools/StripAddonAi.java "${f}" || die
	done

	tools/build-gate.sh engine || die
	OSERTSUITE_BUILD="${MY_PV}" ./release.sh || die
}

src_test() {
	# draws pages in the installed Chrome, which does not start inside portage
	sed -i -e 's/if (!RenderBrowser.available())/if (true)/' \
		tests/osertsuite/proxy/RenderBrowserTest.java || die

	# java takes the home directory from passwd, not from HOME
	local -x TEST_JAVA_OPTS="-Duser.home=${HOME}"
	virtx ./test.sh
}

src_install() {
	java-pkg_newjar "dist/osertsuite_${MY_PV}.jar" osertsuite.jar
	java-pkg_dolauncher osert-suite \
		--main osertsuite.ui.Main \
		-pre "${FILESDIR}/launcher-pre.sh"

	local size
	for size in 16 24 32 48 64 128 256; do
		newicon -s "${size}" "src/osertsuite/ui/icons/osertsuite_${size}.png" osertsuite.png
	done
	doicon -s scalable icon/osertsuite.svg

	echo "Exec=osert-suite" >> icon/osertsuite.desktop || die
	domenu icon/osertsuite.desktop

	einstalldocs
}

pkg_postinst() {
	xdg_pkg_postinst

	if ! use chromedriver; then
		optfeature "the built-in browser and the Render view" www-client/google-chrome
		optfeature "scans and logging in with a browser" www-apps/chromedriver-bin
	fi
}
