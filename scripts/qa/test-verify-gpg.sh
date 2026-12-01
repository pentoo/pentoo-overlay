#!/bin/bash
# Run verify-gpg on the repo's own keyring and commits: today, at times when
# keys are about to expire or have, with keyrings that can't be used, and on
# an unsigned commit.  Creates no keys and signs nothing.  Needs git, gpg and
# python3, and the network for the unsigned commit unless it's in the clone.
#
#   scripts/qa/test-verify-gpg.sh [GLEP63]
#     GLEP63  checkout of https://github.com/projg2/glep63-check

# shellcheck disable=SC2329 # functions called through check
set -uo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
script=${repo}/scripts/qa/verify-gpg
keyring=pentoo/pentoo-core/files/pentoo-keyring.asc
glep63=${1:-}
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
unset GITHUB_ACTIONS GITHUB_STEP_SUMMARY
# a commit from before commits had to be signed
unsigned=e6642d4e7ba6f018b495fd877a86489954afed6e
failed=0

check() {
	local name=$1
	shift
	if "$@"; then
		echo "ok   ${name}"
	else
		echo "FAIL ${name}"
		failed=1
	fi
}
run() {
	out=$("${script}" "$@" 2>&1)
	rc=$?
	printf '%s\n' "${out}" | sed -e 's/^FAIL/fail/' -e 's/^/     /'
}
passes() { [ "${rc}" = 0 ]; }
fails() { [ "${rc}" = 1 ]; }
says() { grep -qE -- "$1" <<< "${out}"; }
silent() { ! says "$1"; }

git -C "${repo}" cat-file -e "${unsigned}^{commit}" 2> /dev/null ||
	git -C "${repo}" fetch -q --depth=1 https://github.com/pentoo/pentoo-overlay.git "${unsigned}"

run -t 20261201T000000
check "keyring and HEAD are good" passes
check "HEAD's signer is named" says '^ok: [0-9a-f]{40} is signed by .+'
check "nothing starts in the user's GNUPGHOME" silent 'agent'

run -t 20280801T000000
check "a key that expires in less than 90 days fails" fails
check "naming the file, key and date" says "^FAIL: ${keyring}: Rick Farina .* expires on 2028-09-14, in less than 90 days"
check "and its subkeys" says "^FAIL: ${keyring}: subkey [0-9A-F]+ of Rick Farina"
check "but no other key" silent 'FAIL: .*Anton'

run -t 20281001T000000
check "an expired key fails" fails
check "saying so" says "^FAIL: ${keyring}: Rick Farina .* has expired"

run -t 20261201T000000 "${unsigned}"
check "an unsigned commit fails" fails
check "saying so" says "^FAIL: commit ${unsigned} has no good signature"

run -t 20261201T000000 -k "${repo}/sec-keys/openpgp-keys-pentoo-release/files/pentoo-release.asc"
check "a commit signed by a key that isn't in the keyring fails" fails
check "saying so" says '^FAIL: commit [0-9a-f]+ has no good signature'

: > "${tmp}/empty.asc"
run -k "${tmp}/empty.asc"
check "an empty keyring fails" fails
check "saying so" says '^FAIL: .*has no keys'

run no-such-commit
check "a commit that doesn't exist fails" fails

if [ -n "${glep63}" ]; then
	export GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY=${tmp}/summary
	run -t 20261201T000000 -g "${glep63}"
	check "GLEP 63 problems don't fail" passes
	check "each key has one warning annotation" test "$(grep -c '^::warning ' <<< "${out}")" = 1
	check "naming the file and key" says "^::warning file=${keyring},title=GLEP 63%3A Anton Bolshakov .*::primary key: .*%0Asubkey"
	check "not GitHub's key" silent 'GLEP 63.*GitHub'
	check "nor about @gentoo.org addresses" silent 'gentoo\.org e-mail'
	check "the summary has the keys and the signer" grep -q 'is signed by' "${tmp}/summary"
	check "and the GLEP 63 warnings" grep -q '^### GLEP 63 warnings for Anton' "${tmp}/summary"
	unset GITHUB_ACTIONS GITHUB_STEP_SUMMARY
	run -g "${tmp}"
	check "a glep63-check that doesn't run fails" fails
fi

exit "${failed}"
