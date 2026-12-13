# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

RUST_MIN_VER="1.99.0"

inherit cargo desktop edo fcaps git-r3 optfeature systemd udev xdg

DESCRIPTION="Records P25, SmartNet, DMR and NXDN trunked systems from SDRs, with a web UI"
HOMEPAGE="https://github.com/TrunkRecorder/trunk-recorder-pro"
EGIT_REPO_URI="https://github.com/TrunkRecorder/trunk-recorder-pro.git"
EGIT_BRANCH="main"

LICENSE="GPL-3+"
# Dependent crate licenses
LICENSE+=" Apache-2.0 BSD CDLA-Permissive-2.0 GPL-2+ ISC MIT MPL-2.0 Unicode-3.0 ZLIB"
# Bundled web interface (npm) licenses
LICENSE+=" web? ( BSD-2 )"
SLOT="0"
IUSE="web"

RDEPEND="acct-group/plugdev"
BDEPEND="
	web? (
		>=dev-lang/rust-1.99.0:*[rust_sysroots_wasm]
		>=net-libs/nodejs-22[npm]
	)
"

DOCS=( README.md CHANGELOG.md )

# Real-time priority for the radios' receive threads; without it they can
# lose samples under load.
FILECAPS=( cap_sys_nice usr/bin/trunk-pro )

export npm_config_audit=false
export npm_config_color=false
export npm_config_foreground_scripts=true
export npm_config_fund=false
export npm_config_optional=true
export npm_config_progress=false
export npm_config_save=false
export npm_config_update_notifier=false

pkg_setup() {
	rust_pkg_setup
	# rust_pkg_setup may pick rust-bin, or a dev-lang/rust built without the wasm32 target.
	if [[ ${MERGE_TYPE} != binary ]] && use web &&
		[[ ! -d $("${RUSTC}" --print sysroot)/lib/rustlib/wasm32-unknown-unknown ]]; then
		die "USE=web needs the selected Rust (${RUST_SLOT}, ${RUST_TYPE}) to have the wasm32-unknown-unknown target: use dev-lang/rust built with USE=rust_sysroots_wasm (ERUST_TYPE_OVERRIDE=source, ERUST_SLOT_OVERRIDE to pick its slot), or USE=-web"
	fi
}

src_unpack() {
	git-r3_src_unpack

	cd "${S}" || die
	cargo_live_src_unpack

	use web || return

	# Live ebuilds only have the network in src_unpack: wasm-bindgen-cli has
	# to be the exact version of the wasm-bindgen crate in Cargo.lock, and the
	# web interface's node modules come from npm.
	local offline=${ECARGO_OFFLINE:-${EVCS_OFFLINE}}
	local wbg_ver=$(sed -n '/^name = "wasm-bindgen"$/{n;s/^version = "\(.*\)"$/\1/p;q}' Cargo.lock)
	[[ -n ${wbg_ver} ]] || die "wasm-bindgen not found in Cargo.lock"
	pushd "${WORKDIR}" >/dev/null || die
	CARGO_HOME="${ECARGO_REGISTRY_DIR}" cargo_env edo "${CARGO}" install ${offline:+--offline} \
		--locked --version "${wbg_ver}" \
		--root "${WORKDIR}/wasm-bindgen" \
		--target-dir "${WORKDIR}/wasm-bindgen-build" \
		wasm-bindgen-cli
	popd >/dev/null || die

	cd "${S}/web" || die
	edo npm ci ${offline:+--offline}
}

src_configure() {
	cargo_src_configure --package trunk-pro --bin trunk-pro
}

src_compile() {
	if use web; then
		pushd web >/dev/null || die
		# cargo_env moves RUSTFLAGS to the host target, so they don't replace
		# the wasm32 rustflags in .cargo/config.toml.
		PATH="${WORKDIR}/wasm-bindgen/bin:${PATH}" npm_config_offline=true \
			cargo_env edo npm run wasm
		npm_config_offline=true edo npm run build
		popd >/dev/null || die
	fi

	cargo_src_compile
}

src_install() {
	dobin "$(cargo_target_dir)/trunk-pro"

	udev_dorules packaging/linux/60-trunk-pro-rtlsdr.rules

	sed -e "s|/usr/local/bin/|${EPREFIX}/usr/bin/|" \
		packaging/linux/trunk-pro.service > "${T}/trunk-pro.service" || die
	systemd_douserunit "${T}/trunk-pro.service"

	newinitd "${FILESDIR}"/trunk-pro.initd trunk-pro
	newconfd "${FILESDIR}"/trunk-pro.confd trunk-pro

	if use web; then
		domenu packaging/linux/trunk-pro.desktop
		doicon -s 256 packaging/icons/trunk-pro.png
		newicon -s scalable packaging/icons/icon.svg trunk-pro.svg
	fi

	einstalldocs
}

pkg_postinst() {
	fcaps_pkg_postinst
	udev_reload
	xdg_pkg_postinst

	elog "Users in the plugdev group (and the logged-in desktop user) can open"
	elog "the SDRs. To run ${PN} headless as a service:"
	elog "  systemd: systemctl --user enable --now trunk-pro"
	elog "  OpenRC:  set TRUNK_PRO_USER in /etc/conf.d/trunk-pro, then"
	elog "           rc-update add trunk-pro default && rc-service trunk-pro start"
	elog "           (or link /etc/init.d/trunk-pro.<user> to trunk-pro, one per user)"
	if use filecaps; then
		elog "trunk-pro has CAP_SYS_NICE, so the dynamic loader ignores LD_LIBRARY_PATH:"
		elog "point it at a UHD or SoapySDR outside the library path with TRUNK_PRO_UHD"
		elog "or TRUNK_PRO_SOAPY instead."
	fi
	if ! use web; then
		elog "Built without the web interface (USE=-web): configure it with its"
		elog "config.json and run it with --start; the API and --ui folder still work."
	fi

	optfeature "USRP support" net-wireless/uhd
	optfeature "bladeRF support" net-wireless/bladerf
	optfeature "SoapySDR device support" net-wireless/soapysdr
}

pkg_postrm() {
	udev_reload
	xdg_pkg_postrm
}
