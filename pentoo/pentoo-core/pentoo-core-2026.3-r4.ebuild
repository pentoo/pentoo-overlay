# Copyright 2020-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Pentoo minimum core requirements"
HOMEPAGE="https://www.pentoo.org"
SRC_URI="amd64? ( https://dev.pentoo.org/~zero/distfiles/pentoo-grubtheme.tar.xz )
		x86? ( https://dev.pentoo.org/~zero/distfiles/pentoo-grubtheme.tar.xz )"
S="${WORKDIR}"

LICENSE="GPL-3"
SLOT="0"
KEYWORDS="~amd64 ~arm ~arm64 ~x86"
IUSE="bluetooth +firmware livecd pentoo-in-a-container pentoo-minimal"

# pkg_postinst trusts the key, so it has to be installed first
RDEPEND="sec-keys/openpgp-keys-pentoo-release"

# Things needed for a running system and not for livecd
PDEPEND="livecd? (
	amd64? ( pentoo/pentoo-livecd )
	x86? ( pentoo/pentoo-livecd )
)"

PDEPEND="${PDEPEND}
	app-editors/nano
	app-editors/vim
	app-crypt/gnupg
	app-portage/gentoolkit
	app-portage/getuto
	app-portage/smart-live-rebuild
	dev-vcs/git
	net-misc/dhcpcd
	bluetooth? ( net-wireless/bluez )
	net-wireless/iw
	net-wireless/wpa_supplicant
	sec-keys/openpgp-keys-gentoo-release
	sys-apps/ethtool
	sys-apps/iproute2
	sys-apps/openrc
	sys-apps/pciutils
	sys-apps/sysvinit
	sys-apps/usbutils
	sys-fs/cryptsetup
	"

#make it even more minimal
PDEPEND="${PDEPEND}
	!pentoo-minimal? (
		app-misc/screen
		app-portage/eix
		app-portage/portage-utils
		app-shells/bash-completion
		media-fonts/fira-code
		media-fonts/fira-sans
		media-fonts/noto-emoji
		media-sound/alsa-utils
		net-dialup/ppp
		net-firewall/iptables
		net-firewall/nftables
		net-misc/kea
		net-misc/mosh
		net-misc/vconfig
		net-wireless/iwd
		sys-apps/plocate
		sys-apps/usb_modeswitch
		elibc_glibc? ( sys-auth/nss-mdns )
		sys-process/htop
		sys-process/lsof
		!pentoo-in-a-container? (
			dev-util/pentoo-udev-rules
			sys-apps/gptfdisk
		)
	)"

#Needed only if not in a container
PDEPEND="${PDEPEND}
	pentoo-in-a-container? (
		!arm? ( app-admin/supervisor )
	)
	!pentoo-in-a-container? (
		app-admin/sudo
		|| ( app-admin/syslog-ng virtual/logger )
		|| ( sys-process/fcron virtual/cron )
		firmware? ( sys-kernel/linux-firmware )
		virtual/linux-sources
		amd64? (
			sys-apps/bolt
		)
		!arm? (
			sys-kernel/genkernel
			|| ( sys-boot/grub[themes] )
			sys-boot/efibootmgr
			!arm64? (
				firmware? ( sys-firmware/intel-microcode )
				sys-power/thermald
				sys-boot/os-prober
			)
		)
	)"

src_install() {
	if use amd64 || use x86; then
		insinto /usr/share/grub/themes/
		doins -r pentoo
	fi

	#/etc
	insinto /etc
	echo "Pentoo Release ${PV}" > pentoo-release
	doins pentoo-release
	newins "${FILESDIR}"/motd-2020.3-r1 motd
	newins "${FILESDIR}"/issue.pentoo.logo issue.pentoo.logo

	#/usr/share/pentoo
	insinto /usr/share/pentoo
	#to make this file run "${FILESDIR}"/update_pentoo-keyring while in "${FILESDIR}"
	doins "${FILESDIR}/pentoo-keyring.asc"

	#/etc/portage/repos.conf
	insinto /etc/portage/repos.conf
	newins "${FILESDIR}/pentoo-r2.conf" pentoo.conf

	dobin "${FILESDIR}"/pentoo-updater
	dobin "${FILESDIR}"/pentoo-trust-helper
	dobin "${FILESDIR}"/pentoo-video-cards

	#/etc/portage/postsync.d
	exeinto /etc/portage/postsync.d
	doexe "${FILESDIR}"/ungit
	newexe "${FILESDIR}"/pentoo-trust-postsync pentoo-trust-helper

	doenvd "${FILESDIR}"/02locale

	use amd64 && doenvd "${FILESDIR}"/99xz-threaded

	insinto /etc/fonts
	doins "${FILESDIR}"/local.conf

	if ! use pentoo-in-a-container; then
		newinitd "${FILESDIR}"/pentoo-linux-symlinks.initd pentoo-linux-symlinks
		newinitd "${FILESDIR}"/pentoo-zram.initd-r6 pentoo-zram
		newconfd "${FILESDIR}"/pentoo-zram.confd pentoo-zram
	fi
}

pkg_preinst() {
	# using root this way is wrong and likely doesn't work right with binpkgs
	# maybe install the file always and delete it in pkg_preinst if it exists?
	if [ -e "${ROOT}/etc/env.d/02locale" ]; then
		rm "${ED}/etc/env.d/02locale" || die
	fi
}

in_runlevel() {
	[[ -n $(compgen -G "${EROOT}/etc/runlevels/*/$1") ]]
}

# acpid is no longer a dependency, so elogind has to handle the power button.
# Outside a runlevel it only starts at the first login.
enable_elogind() {
	in_runlevel acpid || return 0
	in_runlevel elogind && return 0

	if [[ ! -e ${EROOT}/etc/init.d/elogind ]]; then
		ewarn "pentoo-core no longer depends on acpid, and elogind isn't installed to handle"
		ewarn "the power button. To keep acpid, run: emerge --noreplace sys-power/acpid"
		return
	fi

	mkdir -p "${EROOT}/etc/runlevels/boot" || die
	ln -s /etc/init.d/elogind "${EROOT}/etc/runlevels/boot/" || die
	elog "elogind now starts at boot and handles the power button instead of acpid."
	elog "It also suspends when a laptop's lid is closed. To turn that off, put this in"
	elog "/etc/elogind/logind.conf.d/lid.conf:"
	elog "  [Login]"
	elog "  HandleLidSwitch=ignore"
	elog "To stop starting elogind at boot, run: rc-update del elogind boot"
}

pkg_postinst() {
	if [[ -z ${ROOT} ]] && has_version app-portage/getuto &&
		has_version sec-keys/openpgp-keys-gentoo-release &&
		has_version sec-keys/openpgp-keys-pentoo-release; then
		"${EROOT}"/usr/bin/pentoo-trust-helper ||
			ewarn "Trusting the Pentoo binhost key failed, run pentoo-trust-helper as root"
	else
		ewarn "Run pentoo-updater or pentoo-trust-helper as root to trust the Pentoo binhost key"
	fi

	# before 2026.3-r1, pentoo-desktop's postinst still has to see this link
	if ! has_version "<pentoo/pentoo-desktop-2026.3-r1"; then
		rm -f "${EROOT}"/etc/runlevels/*/pentoo-powersave || die
	fi

	local old
	for old in ${REPLACING_VERSIONS}; do
		if ver_test "${old}" -lt 2026.3-r4 && ! use pentoo-in-a-container; then
			enable_elogind
			break
		fi
	done
}
