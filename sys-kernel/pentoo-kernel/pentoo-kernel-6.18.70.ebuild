# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit kernel-build

MY_P=linux-${PV%.*}
GENPATCHES_P=genpatches-${PV%.*}-60
# config-${ARCH}-${PENTOO_CONFIG_PV} in sys-kernel/pentoo-sources/files
PENTOO_CONFIG_PV=${PV}

DESCRIPTION="Linux kernel built with the Pentoo patches and kernel config"
HOMEPAGE="https://github.com/pentoo/pentoo-overlay/tree/master/sys-kernel/pentoo-kernel"
SRC_URI="
	https://cdn.kernel.org/pub/linux/kernel/v$(ver_cut 1).x/${MY_P}.tar.xz
	https://distfiles.gentoo.org/pub/proj/kernel/genpatches/${GENPATCHES_P}.base.tar.xz
	https://distfiles.gentoo.org/pub/proj/kernel/genpatches/${GENPATCHES_P}.extras.tar.xz
	experimental? (
		https://distfiles.gentoo.org/pub/proj/kernel/genpatches/${GENPATCHES_P}.experimental.tar.xz
	)
"
S=${WORKDIR}/${MY_P}

# Not keyworded until it has been tested by hand on real Pentoo installs,
# not only in a VM.
#KEYWORDS="~amd64 ~x86"
IUSE="debug experimental footgun +lts"

IDEPEND="initramfs? ( sys-kernel/pentoo-dracut )"

QA_FLAGS_IGNORED="
	usr/src/linux-.*/arch/x86/tools/relocs
	usr/src/linux-.*/scripts/.*
	usr/src/linux-.*/tools/objtool/.*
	usr/src/linux-.*/vmlinux
"
# https://bugs.gentoo.org/968858
QA_EXECSTACK="usr/src/linux-*/certs/*.o"

src_unpack() {
	unpack "${MY_P}.tar.xz"
	mkdir "${WORKDIR}/genpatches" || die
	cd "${WORKDIR}/genpatches" || die
	unpack "${GENPATCHES_P}.base.tar.xz" "${GENPATCHES_P}.extras.tar.xz"
	use experimental && unpack "${GENPATCHES_P}.experimental.tar.xz"
}

src_prepare() {
	eapply "${WORKDIR}/genpatches"
	eapply "${FILESDIR}/4004_zd1211rw-inject+dbi-fix-4.7ish.patch"
	eapply "${FILESDIR}/4006_kali-wifi-injection-safe.patch"
	eapply "${FILESDIR}/4007_kali-wifi-injection-rtl8187.patch"
	eapply "${FILESDIR}/4400_logo_larry_the_cow.patch"
	use footgun && eapply "${FILESDIR}/4005_kali-wifi-injection-unsafe.patch"

	default

	sed -i -e "s:^\(EXTRAVERSION =\).*:\1 -pentoo:" Makefile || die

	case ${ARCH} in
		amd64 | x86) ;;
		*) die "Unsupported arch ${ARCH}" ;;
	esac
	cp "${FILESDIR}/config-${ARCH}-${PENTOO_CONFIG_PV}" .config || die
	echo 'CONFIG_LOCALVERSION="-dist"' > "${T}/version.config" || die
	local merge_configs=( "${T}/version.config" )
	if use debug; then
		printf "%s\n" "# CONFIG_DEBUG_INFO_NONE is not set" CONFIG_DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT=y \
			> "${T}/debug.config" || die
		merge_configs+=( "${T}/debug.config" )
	fi

	kernel-build_merge_configs "${merge_configs[@]}"
}
