# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=9

DESCRIPTION="Meta package for Pentoo kernel sources"
SLOT="0"
KEYWORDS="amd64 arm arm64 x86"
IUSE="lts"

# The logic flow:
#  If we install virtual/pentoo-sources we want sys-kernel/pentoo-sources or sys-kernel/pentoo-kernel
#  If we have the lts use flag set, we have to have one of them installed with the lts flag set AND
#  neither installed without the lts flag set otherwise we might accidently build a non-lts kernel.

# The - indicates the existing use flag must be disabled
# The (-) indicates that the missing flag is assumed to be disabled
# if this is simplified to [lts?(-)] it would allow users who previously had lts unset to keep non-lts kernels
# installed which breaks the intent
RDEPEND="
	!lts? ( || ( sys-kernel/pentoo-sources sys-kernel/pentoo-kernel ) )
	lts? (
		|| ( sys-kernel/pentoo-sources[lts(-)] sys-kernel/pentoo-kernel[lts(-)] )
		!sys-kernel/pentoo-sources[-lts(-)]
		!sys-kernel/pentoo-kernel[-lts(-)]
	)
"
