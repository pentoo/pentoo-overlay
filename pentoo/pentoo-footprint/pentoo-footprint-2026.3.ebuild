# Copyright 1999-2025 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Pentoo footprint meta ebuild"
HOMEPAGE="https://www.pentoo.org"

LICENSE="GPL-3"
SLOT="0"
KEYWORDS="~amd64 ~x86"
IUSE="pentoo-full"

# requires uvloop which needs old cython
#!x86? ( net-analyzer/theHarvester )
PDEPEND="
	net-analyzer/whatweb
	net-analyzer/wafw00f
	net-analyzer/amass

	pentoo-full? (
		net-analyzer/sublist3r
		net-analyzer/subfinder
		net-analyzer/fierce
		amd64? ( net-analyzer/dnsrecon )
		net-analyzer/metagoofil
		net-analyzer/p0f
		net-analyzer/scanssh
		net-analyzer/siphon
		net-analyzer/xprobe
	)"
