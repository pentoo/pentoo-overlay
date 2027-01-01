# Copyright 1999-2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DISTUTILS_USE_PEP517=poetry
PYTHON_COMPAT=( python3_{12..14} )

inherit distutils-r1 optfeature

DESCRIPTION="Modern Text User Interface framework"
HOMEPAGE="
	https://textual.textualize.io/
	https://github.com/Textualize/textual
	https://pypi.org/project/textual/
"
SRC_URI="https://github.com/Textualize/textual/archive/refs/tags/v${PV}.tar.gz -> ${P}.gh.tar.gz"

LICENSE="MIT"
SLOT="0"
KEYWORDS="amd64 ~arm64"

RDEPEND="
	>=dev-python/markdown-it-py-2.1.0[${PYTHON_USEDEP}]
	>=dev-python/mdit-py-plugins-0.3.0[${PYTHON_USEDEP}]
	>=dev-python/platformdirs-3.6.0[${PYTHON_USEDEP}]
	<dev-python/platformdirs-5[${PYTHON_USEDEP}]
	>=dev-python/pygments-2.19.2[${PYTHON_USEDEP}]
	<dev-python/pygments-3[${PYTHON_USEDEP}]
	>=dev-python/rich-14.2.0[${PYTHON_USEDEP}]
	>=dev-python/typing-extensions-4.4.0[${PYTHON_USEDEP}]
	<dev-python/typing-extensions-5[${PYTHON_USEDEP}]
"

RESTRICT="test"

DOCS+=( {CHANGELOG,README}.md )

pkg_postinst() {
	optfeature_header "Install additional packages for syntax highlighting:"
	optfeature "Bash" "dev-libs/tree-sitter-bash[python]"
	optfeature "C" "dev-libs/tree-sitter-c[python]"
	optfeature "C++" "dev-libs/tree-sitter-cpp[python]"
	optfeature "HTML" "dev-libs/tree-sitter-html[python]"
	optfeature "JavaScript" "dev-libs/tree-sitter-javascript[python]"
	optfeature "JSON" "dev-libs/tree-sitter-json[python]"
	optfeature "Python" "dev-libs/tree-sitter-python[python]"
	optfeature "Rust" "dev-libs/tree-sitter-rust[python]"
}
