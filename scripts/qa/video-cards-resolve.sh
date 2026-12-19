#!/bin/bash
# Check pentoo/pentoo-core/files/pentoo-video-cards against the current gentoo tree and this
# overlay: every VIDEO_CARDS value it can print (column 4 of
# scripts/qa/video-cards/cases) must be a real video_cards_* flag and must
# resolve with pentoo/pentoo, and the device lists in the script must match
# Mesa's PCI ID headers and the NVIDIA driver's supported chips.  Needs
# network access.  Runs as root inside a pentoo-core-ci container that has the
# gentoo tree and this overlay, so it refuses to run anywhere else.  Run it
# from the repository root on the host with:
#
#   docker build --no-cache --progress=plain --output type=cacheonly . -f scripts/qa/Dockerfile.video-cards
#
# OVT_GENTOO_DIR is gentoo's app-emulation/open-vm-tools directory to compare
# the overlay's fork with, instead of the one in the gentoo repo.
# VIDEO_CARDS_SCRIPT is the script to check instead of
# pentoo/pentoo-core/files/pentoo-video-cards, for testing the checks.
# VIDEO_CARDS_RESOLVE_JOBS is the number of emerge runs in parallel
# (default: the CPU count, at most 6).
set -u

if [ ! -e /.dockerenv ] && [ "${VIDEO_CARDS_RESOLVE_ALLOW:-}" != yes ]; then
	echo "refusing to run outside a container (set VIDEO_CARDS_RESOLVE_ALLOW=yes to override)" >&2
	exit 2
fi
if [ "$(id -u)" != 0 ]; then
	echo "must run as root" >&2
	exit 2
fi

src=$(realpath "$(dirname "$(realpath "$0")")/../..")
script=${VIDEO_CARDS_SCRIPT:-${src}/pentoo/pentoo-core/files/pentoo-video-cards}
cases=${src}/scripts/qa/video-cards/cases
explain=${src}/scripts/qa/explain-failure
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
failed=0
start=${SECONDS}

jobs_max=${VIDEO_CARDS_RESOLVE_JOBS:-$(nproc)}
[ "${jobs_max}" -le 6 ] || [ -n "${VIDEO_CARDS_RESOLVE_JOBS:-}" ] || jobs_max=6

sandbox_features="-getbinpkg -ipc-sandbox -network-sandbox -pid-sandbox"
resolve_pkgs=(pentoo/pentoo media-libs/mesa x11-base/xorg-drivers x11-libs/libdrm pentoo/pentoo-opencl)
flag_pkgs=(media-libs/mesa x11-base/xorg-drivers x11-libs/libdrm pentoo/pentoo-system pentoo/pentoo-opencl)

fail() {
	echo "FAIL: $*"
	failed=1
}

fetch() {
	curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 -o "$2" "$1"
}

# prints the visible versions of an atom, oldest first
visible() {
	python3 -I -c '
import sys
import portage
portdb = portage.db[portage.root]["porttree"].dbapi
print("\n".join(portdb.xmatch("match-visible", sys.argv[1])))
' "$1"
}

# prints the lists in the script, one "name: values" line per list
script_lists() {
	python3 -I - "$1" <<'EOF'
import re, sys

text = open(sys.argv[1]).read()
for name in ("intel_gen3", "intel_gen8_11", "nvidia_current", "nvidia_580", "nvidia_old", "nvidia_last_580"):
    value = r'([^"\n]*)"?$' if name == "nvidia_last_580" else r'"([^"]*)"'
    m = re.search(r"^" + name + "=" + value, text, re.M)
    if not m:
        sys.exit("FAIL: " + name + " not found in " + sys.argv[1])
    print(name + ": " + " ".join(m.group(1).split()))
EOF
}

# usage: make_config DIR VALUE: a copy of /etc/portage under DIR with VIDEO_CARDS
# set in its make.conf, like a user sets it (VALUE @profile removes it, leaving
# the profile's default), and pentoo-cracking[opencl], which is what pulls in
# hashcat and pentoo-opencl; for PORTAGE_CONFIGROOT
make_config() {
	local dir=$1 value=$2 profile
	mkdir -p "${dir}/etc"
	cp -a /etc/portage "${dir}/etc/portage"
	if [ -L /etc/portage/make.profile ]; then
		profile=$(readlink -f /etc/portage/make.profile)
		ln -sfn "${profile}" "${dir}/etc/portage/make.profile"
	fi
	sed -i '/^[[:space:]]*VIDEO_CARDS=/d' "${dir}/etc/portage/make.conf"
	[ "${value}" = @profile ] || printf '\nVIDEO_CARDS="%s"\n' "${value}" >> "${dir}/etc/portage/make.conf"
	if [ -d "${dir}/etc/portage/package.use" ]; then
		echo "pentoo/pentoo-cracking opencl" > "${dir}/etc/portage/package.use/zz-video-cards"
	else
		echo "pentoo/pentoo-cracking opencl" >> "${dir}/etc/portage/package.use"
	fi
}

# usage: portage_pretend DIR OUTPUT ARG...
portage_pretend() {
	local dir=$1 out=$2
	shift 2
	PORTAGE_CONFIGROOT=${dir} FEATURES="${sandbox_features}" \
		emerge --getbinpkg=n --buildpkg=n --pretend --verbose "$@" > "${out}" 2>&1
}

resolve_one() {
	local n=$1 value=$2 dir
	dir=${work}/cfg-${n}
	make_config "${dir}" "${value}"
	portage_pretend "${dir}" "${work}/emerge-${n}.out" \
		--jobs="$(nproc)" --deep --update --newuse --with-bdeps=y "${resolve_pkgs[@]}"
	echo "$?" > "${work}/emerge-${n}.rc"
}

# prints the lines of an ebuild without its "# pentoo:" comments and without
# the resolutionkms? ( ... ) block; with mode=block, only that block
ovt_filter() {
	awk -v mode="$1" '
		function depth_of(s,   o, c) {
			o = gsub(/\(/, "(", s)
			c = gsub(/\)/, ")", s)
			return o - c
		}
		mode == "rest" && /^# pentoo:/ { next }
		inblock {
			depth += depth_of($0)
			if (depth <= 0) inblock = 0
			if (mode == "block") print
			next
		}
		/resolutionkms\? \(/ {
			depth = depth_of($0)
			inblock = depth > 0
			if (mode == "block") print
			next
		}
		mode == "rest" { print }
	' "$2"
}

# The overlay's app-emulation/open-vm-tools is gentoo's package with the
# [-video_cards_vmware] requirement removed from the resolutionkms
# dependencies; OVT_GENTOO_DIR is gentoo's package directory, for testing.
check_ovt_fork() {
	local g o e names_g names_o diff_names sync same
	g=${OVT_GENTOO_DIR:-$(portageq get_repo_path / gentoo)/app-emulation/open-vm-tools}
	o=${src}/app-emulation/open-vm-tools
	if ! grep -q -e '-video_cards_vmware' "${g}"/*.ebuild 2> /dev/null; then
		fail "gentoo no longer blocks video_cards_vmware in open-vm-tools: delete app-emulation/open-vm-tools from the overlay"
		return
	fi
	sync="copy gentoo's ebuild/files again, then drop [-video_cards_vmware] from the resolutionkms dependencies and keep the # pentoo: comment"
	names_g=$(cd "${g}" && ls -- *.ebuild 2> /dev/null)
	names_o=$(cd "${o}" && ls -- *.ebuild 2> /dev/null)
	if [ "${names_g}" != "${names_o}" ]; then
		diff_names=$(diff <(echo "${names_g}") <(echo "${names_o}") | sed -n 's/^< \(.*\)/only in gentoo: \1/p; s/^> \(.*\)/only in the overlay: \1/p' | tr '\n' ' ')
		fail "the ebuilds of app-emulation/open-vm-tools differ between gentoo and the overlay (${diff_names% }): sync the fork with gentoo: ${sync}"
		return
	fi
	for e in ${names_g}; do
		if ! diff -q <(ovt_filter rest "${g}/${e}") <(ovt_filter rest "${o}/${e}") > /dev/null; then
			fail "${e} differs between gentoo and the overlay outside the resolutionkms dependencies: ${sync}"
		elif ovt_filter block "${o}/${e}" | grep -q video_cards_vmware; then
			fail "the resolutionkms dependencies of ${e} in the overlay still mention video_cards_vmware: ${sync}"
		else
			echo "   ok   ${e}: equal to gentoo except for the # pentoo: comments and the resolutionkms dependencies"
		fi
	done
	same=1
	if ! cmp -s "${g}/metadata.xml" "${o}/metadata.xml"; then
		fail "metadata.xml of app-emulation/open-vm-tools differs between gentoo and the overlay: ${sync}"
		same=
	fi
	if ! diff -r "${g}/files" "${o}/files" > /dev/null 2>&1; then
		fail "files/ of app-emulation/open-vm-tools differs between gentoo and the overlay ($(diff -rq "${g}/files" "${o}/files" 2>&1 | tr '\n' ' ')): ${sync}"
		same=
	fi
	[ -z "${same}" ] || echo "   ok   files/ and metadata.xml are identical to gentoo's"
}

# --- distinct VIDEO_CARDS values of the cases ---
values=()
while IFS= read -r v; do
	values+=("${v}")
done < <(
	while IFS='|' read -r name _ _ expected _ _; do
		case ${name} in '' | '#'*) continue ;; esac
		printf '%s\n' "${expected}"
	done < "${cases}" | sort -u
)
make_config "${work}/cfg-profile" @profile
profile_value=$(PORTAGE_CONFIGROOT=${work}/cfg-profile portageq envvar VIDEO_CARDS)
tokens=$(printf '%s\n' "${values[@]}" "${profile_value}" | tr ' ' '\n' | sort -u | grep -v '^$')
values+=(@profile)
echo "== the profile's default VIDEO_CARDS (@profile): ${profile_value}"
echo "== ${#values[@]} VIDEO_CARDS values from ${cases#"${src}"/}: $(printf '[%s] ' "${values[@]}")"

# --- a. the values exist ---
echo
echo "== a. every VIDEO_CARDS token is a flag of a package that uses it"
declare -A iuse=()
for p in "${flag_pkgs[@]}"; do
	cpv=$(visible "${p}" | tail -n 1)
	if [ -z "${cpv}" ]; then
		fail "${p} has no visible version"
		continue
	fi
	iuse[${p}]=" $(portageq metadata / ebuild "${cpv}" IUSE | tr ' ' '\n' | sed 's/^[+-]//' | tr '\n' ' ')"
	echo "   ${cpv}"
done
for t in ${tokens}; do
	users=()
	for p in "${!iuse[@]}"; do
		[[ ${iuse[${p}]} == *" video_cards_${t} "* ]] && users+=("${p}")
	done
	if [ "${#users[@]}" = 0 ]; then
		fail "VIDEO_CARDS value ${t} is not a video_cards_${t} flag of any of ${flag_pkgs[*]}: replace it in the cases file and in pentoo/pentoo-core/files/pentoo-video-cards, which prints it"
	else
		echo "   ok   ${t}: $(printf '%s\n' "${users[@]}" | sort | tr '\n' ' ')"
	fi
done

# --- b. the values resolve ---
echo
echo "== b. every VIDEO_CARDS value resolves (${jobs_max} emerge runs in parallel)"
n=0
for v in "${values[@]}"; do
	while [ "$(jobs -rp | wc -l)" -ge "${jobs_max}" ]; do
		wait -n
	done
	resolve_one "${n}" "${v}" &
	n=$((n + 1))
done
wait
for i in "${!values[@]}"; do
	v=${values[${i}]}
	out=${work}/emerge-${i}.out
	rc=$(<"${work}/emerge-${i}.rc")
	problems=()
	[ "${rc}" = 0 ] || problems+=("emerge exited with ${rc}")
	grep -q "skipped due to unsatisfied dependencies" "${out}" && problems+=("updates skipped due to unsatisfied dependencies")
	grep -q "Multiple package instances within a single package slot" "${out}" && problems+=("slot conflict")
	grep -q "REQUIRED_USE flag constraints are unsatisfied" "${out}" && problems+=("REQUIRED_USE not satisfied")
	extra=
	for pkg in hashcat pentoo-opencl; do
		if grep -Eq "^\[(ebuild|binary) .*\] +[a-z-]+/${pkg}-[0-9]" "${out}"; then
			extra+=" ${pkg}=yes"
		else
			extra+=" ${pkg}=no"
		fi
	done
	extra+=" packages=$(grep -cE '^\[(ebuild|binary)' "${out}")"
	if [ "${#problems[@]}" = 0 ]; then
		echo "   ok   VIDEO_CARDS=\"${v}\":${extra}"
	else
		echo "   ----- emerge output for VIDEO_CARDS=\"${v}\" (from the first error) -----"
		if grep -q '^!!! ' "${out}"; then
			sed -n '/^!!! /,$p' "${out}" | head -n 80
		else
			tail -n 60 "${out}"
		fi
		echo "   -----"
		fail "VIDEO_CARDS=\"${v}\" doesn't resolve with ${resolve_pkgs[*]} (${problems[*]}): $("${explain}" emerge "${out}"); change the value in pentoo/pentoo-core/files/pentoo-video-cards and the cases file, or the pentoo ebuilds it conflicts with"
	fi
done

# --- c. the lists in the script are up to date ---
echo
echo "== c. the device lists in $(basename "${script}") are current"
script_lists "${script}" > "${work}/lists" || failed=1
cat "${work}/lists"

echo
echo "-- Mesa PCI IDs"
mesa=$(visible media-libs/mesa | tail -n 1)
mesa_ver=${mesa#media-libs/mesa-}
mesa_ver=${mesa_ver%-r[0-9]*}
mesa_tag=mesa-${mesa_ver//_/-}
echo "   best visible ${mesa}, tag ${mesa_tag}"
mesa_ok=1
for h in i915 iris; do
	if ! fetch "https://gitlab.freedesktop.org/mesa/mesa/-/raw/${mesa_tag}/include/pci_ids/${h}_pci_ids.h" "${work}/${h}_pci_ids.h"; then
		fail "can't download include/pci_ids/${h}_pci_ids.h of Mesa tag ${mesa_tag} (best visible media-libs/mesa is ${mesa_ver}); if the tag has another name or the header moved, update scripts/qa/video-cards-resolve.sh"
		mesa_ok=
	fi
done
if [ -n "${mesa_ok}" ]; then
	python3 -I - "${work}/lists" "${work}/i915_pci_ids.h" "${work}/iris_pci_ids.h" "${mesa_tag}" <<'EOF' || failed=1
import re, sys

lists = {}
for line in open(sys.argv[1]):
    name, _, values = line.partition(": ")
    lists[name] = set(values.split())
tag = sys.argv[4]
ok = True


def chipsets(path):
    text = open(path).read()
    return re.findall(r'CHIPSET\(\s*0x([0-9a-fA-F]{4})\s*,\s*([A-Za-z0-9_]+)', text)


def compare(name, header, want):
    global ok
    have = lists[name]
    if not want:
        print("FAIL: found no matching CHIPSET lines in " + header + " of " + tag + ", has the header format changed? update scripts/qa/video-cards-resolve.sh")
        ok = False
    elif have != want:
        msg = "FAIL: " + name + " in pentoo/pentoo-core/files/pentoo-video-cards differs from " + header + " of Mesa " + tag + ": change it"
        if want - have:
            msg += ", add " + " ".join(sorted(want - have))
        if have - want:
            msg += ", remove " + " ".join(sorted(have - want))
        print(msg)
        ok = False
    else:
        print("   ok   " + name + ": " + str(len(have)) + " IDs match " + header)


i915 = {i.lower() for i, _ in chipsets(sys.argv[2])}
compare("intel_gen3", "include/pci_ids/i915_pci_ids.h", i915)
families = re.compile(r"(bdw|skl|kbl|cfl|glk|bxt|icl|ehl)(_|$)")
iris = {i.lower() for i, fam in chipsets(sys.argv[3]) if families.match(fam.lower())}
compare("intel_gen8_11", "include/pci_ids/iris_pci_ids.h (families bdw skl kbl cfl glk bxt icl ehl)", iris)
sys.exit(0 if ok else 1)
EOF
fi

echo
echo "-- NVIDIA families"
mapfile -t nvidia < <(visible x11-drivers/nvidia-drivers | tac)
if [ "${#nvidia[@]}" = 0 ]; then
	fail "x11-drivers/nvidia-drivers has no visible version"
fi
nvidia_page=
for cpv in "${nvidia[@]}"; do
	ver=${cpv#x11-drivers/nvidia-drivers-}
	ver=${ver%-r[0-9]*}
	if fetch "https://download.nvidia.com/XFree86/Linux-x86_64/${ver}/README/supportedchips.html" "${work}/supportedchips.html"; then
		nvidia_page=${ver}
		break
	fi
	echo "   no supportedchips.html for ${ver}, trying the next newest visible version"
done
if [ -z "${nvidia_page}" ]; then
	fail "can't download supportedchips.html for any visible x11-drivers/nvidia-drivers version (${nvidia[*]}): check download.nvidia.com and the URL in scripts/qa/video-cards-resolve.sh"
else
	echo "   newest visible ${nvidia[0]}, supported chips of ${nvidia_page}"
	pci=
	if fetch https://pci-ids.ucw.cz/v2.2/pci.ids "${work}/pci.ids"; then
		pci=${work}/pci.ids
		echo "   pci.ids from pci-ids.ucw.cz"
	else
		for f in /usr/share/hwdata/pci.ids /usr/share/misc/pci.ids; do
			[ -r "${f}" ] && pci=${f} && break
		done
		echo "   pci.ids from ${pci:-nowhere}, the download failed"
	fi
	if [ -z "${pci}" ]; then
		fail "no pci.ids to look the NVIDIA device names up in"
	else
		python3 -I - "${work}/lists" "${work}/supportedchips.html" "${pci}" "${nvidia_page}" <<'EOF' || failed=1
import re, sys

lists = {}
for line in open(sys.argv[1]):
    name, _, values = line.partition(": ")
    lists[name] = set(values.split())
html = open(sys.argv[2], errors="replace").read()
version = sys.argv[4]

names = {}
in_nvidia = False
for line in open(sys.argv[3], errors="replace"):
    if re.match(r"[0-9a-f]{4}  ", line):
        if in_nvidia:
            break
        in_nvidia = line.startswith("10de  ")
    elif in_nvidia:
        m = re.match(r"\t([0-9a-f]{4})  (.*)", line)
        if m:
            names[m.group(1)] = m.group(2)


def families(ids):
    fam = {}
    for i in ids:
        m = re.match(r"[A-Za-z]+", names.get(i.lower(), ""))
        if m:
            fam.setdefault(m.group(0), i)
    return fam


parts = re.split(r'(?:name|id)="(legacy_[0-9.]+xx)"', html)
cell = r"<td[^>]*>\s*([0-9A-F]{4})\s*</td>"
current_ids = re.findall(cell, parts[0])
best = {}
for i in range(1, len(parts), 2):
    ids = re.findall(cell, parts[i + 1])
    if len(ids) > len(best.get(parts[i], [])):
        best[parts[i]] = ids

ok = True
if not current_ids:
    print("FAIL: found no device IDs in the current table of supportedchips.html of " + version + ", has the page format changed? update scripts/qa/video-cards-resolve.sh")
    sys.exit(1)

expected = {}
for fam in families(current_ids):
    expected.setdefault(fam, set()).add("nvidia_current")
for table, ids in best.items():
    branch = int(table[len("legacy_"):].split(".")[0])
    if branch > 580:
        print("FAIL: supportedchips.html of " + version + " has a " + table + " table (" + " ".join(sorted(families(ids))) + "): pentoo/pentoo-core/files/pentoo-video-cards has no list for the " + str(branch) + " branch, add one and change the nvidia branch in its mask advice")
        ok = False
        continue
    target = "nvidia_580" if branch == 580 else "nvidia_old"
    for fam in families(ids):
        expected.setdefault(fam, set()).add(target)

for fam, targets in sorted(expected.items()):
    if len(targets) > 1:
        print("FAIL: NVIDIA family " + fam + " is in more than one table of supportedchips.html of " + version + " (" + ", ".join(sorted(targets)) + "): pentoo/pentoo-core/files/pentoo-video-cards can't tell its cards apart by family, split it by name or device ID")
        ok = False
        continue
    target = next(iter(targets))
    if fam not in lists[target]:
        print("FAIL: NVIDIA family " + fam + " is in the " + {"nvidia_current": "current", "nvidia_580": "legacy_580.xx", "nvidia_old": "older legacy"}[target] + " table of nvidia-drivers " + version + " but not in " + target + " in pentoo/pentoo-core/files/pentoo-video-cards: add " + fam + " to " + target)
        ok = False
    for other in ("nvidia_current", "nvidia_580", "nvidia_old"):
        if other != target and fam in lists[other]:
            print("FAIL: NVIDIA family " + fam + " belongs in " + target + " (nvidia-drivers " + version + ") but is also in " + other + " in pentoo/pentoo-core/files/pentoo-video-cards: remove it from " + other)
            ok = False
if ok:
    for target in ("nvidia_current", "nvidia_580", "nvidia_old"):
        print("   ok   " + target + ": " + " ".join(sorted(f for f, t in expected.items() if t == {target})) + " are in the script")
sys.exit(0 if ok else 1)
EOF
	fi
fi

echo
echo "-- NVIDIA 580 branch and masked branches"
v580=$(visible '=x11-drivers/nvidia-drivers-580*' | tail -n 1)
last580=$(sed -n 's/^nvidia_last_580: //p' "${work}/lists")
if [ -z "${v580}" ]; then
	fail "no visible =x11-drivers/nvidia-drivers-580*: the 580 branch is gone, so GM/GP/GV cards need nouveau; move nvidia_580 into nvidia_old in pentoo/pentoo-core/files/pentoo-video-cards and drop its mask advice"
else
	echo "   ok   ${v580} is visible"
fi
if [ "${last580}" != 581 ]; then
	fail "nvidia_last_580 is ${last580:-unset} in pentoo/pentoo-core/files/pentoo-video-cards: it has to be 581, the first version above the 580 branch that the advice masks"
else
	echo "   ok   nvidia_last_580=581"
fi
for slot in 470 390; do
	v=$(visible "x11-drivers/nvidia-drivers:0/${slot}" | tail -n 1)
	if [ -n "${v}" ]; then
		fail "${v} is visible again: pentoo/pentoo-core/files/pentoo-video-cards could offer the ${slot} branch to its cards instead of nouveau, move the families supported by it out of nvidia_old and add mask advice"
	else
		echo "   ok   x11-drivers/nvidia-drivers:0/${slot} is masked or gone"
	fi
done

echo
echo "== d. the open-vm-tools fork matches gentoo"
check_ovt_fork

echo
if [ "${failed}" = 0 ]; then
	echo "all video-cards checks passed in $((SECONDS - start))s"
else
	echo "video-cards checks FAILED in $((SECONDS - start))s, see the FAIL lines above"
fi
exit "${failed}"
