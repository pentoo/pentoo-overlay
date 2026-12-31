#!/bin/bash
# Press the ACPI power button of a virtual machine and check which services
# shut it down: elogind alone, acpid alone, both or neither.  Also checks that
# power-profiles-daemon starts under OpenRC and answers.  The machine is the
# pentoo-core image with acpid and power-profiles-daemon added, on the kernel
# given.  Needs docker, a readable /dev/kvm, about 10G in ${TMPDIR:-/tmp} and
# a gentoo repository.  Not run in CI.  From the repository root:
#
#   scripts/qa/test-power-button.sh [BZIMAGE MODULES_DIR]
#
# BZIMAGE needs virtio-blk, ext4 and the serial console built in.  Defaults:
# /usr/src/linux/arch/x86/boot/bzImage and /lib/modules/$(uname -r).
# IMAGE and GENTOO_REPO override the image and the gentoo repository, KEEP=1
# keeps the work directory with the console logs.  The prepared image is kept
# as power-button-rootfs: "docker rmi" it to install current packages.
set -euo pipefail

kernel=$(realpath "${1:-/usr/src/linux/arch/x86/boot/bzImage}")
modules=$(realpath "${2:-/lib/modules/$(uname -r)}")
image=${IMAGE:-pentoolinux/pentoo-core}
gentoo=${GENTOO_REPO:-/var/db/repos/gentoo}
overlay=$(realpath "$(dirname "$(realpath "$0")")/../..")

for f in "${kernel}" "${modules}/modules.dep" "${gentoo}/profiles" /dev/kvm; do
	[[ -r ${f} ]] || { echo "${f} isn't readable" >&2; exit 2; }
done

work=$(mktemp -d)
rootfs=power-button-rootfs
container=${rootfs}-$$
qemu=power-button-qemu
# shellcheck disable=SC2329 # run by the trap
cleanup() {
	docker rm -f "${container}" >/dev/null 2>&1 || true
	if [[ ${KEEP:-0} == 1 ]]; then
		rm -f "${work}/disk.img"
		echo "console logs: ${work}"
	else
		rm -rf "${work}"
	fi
}
trap cleanup EXIT

# The guest's first process: sets up the runlevels for the case named on the
# kernel command line, then becomes the real init.
cat > "${work}/test-init" <<'GUEST'
#!/bin/bash
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
mount -t proc proc /proc
# OpenRC takes a system with this file for a container and mounts no cgroups
rm -f /.dockerenv
[[ $(< /proc/cmdline) =~ testcase=([a-z-]+) ]]
testcase=${BASH_REMATCH[1]}
rc-update add udev sysinit
rc-update add udev-trigger sysinit
case ${testcase} in
	elogind|elogind-login) rc-update add dbus default; rc-update add elogind boot ;;
	elogind-off|elogind-off-login) rc-update add dbus default ;;
	acpid) rc-update add acpid default ;;
	both) rc-update add dbus default; rc-update add elogind boot; rc-update add acpid default ;;
	profiles) rc-update add dbus default; rc-update add power-profiles-daemon default ;;
esac
if [[ ${testcase} == *-login ]]; then
	sed -i '/^c1:/s/agetty/agetty --autologin tester/' /etc/inittab
fi
echo "tr:345:once:/test-report ${testcase}" >> /etc/inittab
umount /proc
exec /sbin/init
GUEST

# loginctl would start elogind over D-Bus, so sessions are read from /run.  The
# directory also holds fifos, which block grep.
cat > "${work}/test-report" <<'GUEST'
#!/bin/bash
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
exec > /dev/ttyS0 2>&1
if [[ $1 == *-login ]]; then
	for _ in {1..30}; do
		pgrep -u tester bash >/dev/null && break
		sleep 1
	done
fi
sleep 5
for p in elogind elogind-daemon acpid dbus-daemon power-profiles-daemon; do
	pidof "${p}" >/dev/null && echo "TEST-RUNNING ${p}"
done
find /run/systemd/sessions -type f -exec grep -h '^USER=' {} + 2>/dev/null | sed 's/^/TEST-SESSION /'
pgrep -u tester bash >/dev/null && echo "TEST-LOGGED-IN tester"
if [[ $1 == profiles ]]; then
	rc-service power-profiles-daemon status
	powerprofilesctl get | sed 's/^/TEST-PROFILE /'
	powerprofilesctl list
fi
echo TEST-READY
GUEST

step() { printf '== %(%T)T %s\n' -1 "$*"; }

if ! docker image inspect "${rootfs}" >/dev/null 2>&1; then
	step "installing acpid and power-profiles-daemon in ${image}"
	# shellcheck disable=SC2016 # expanded in the container
	nice docker run --name "${container}" \
		-v "${gentoo}:/var/db/repos/gentoo:ro" -v "${overlay}:/var/db/repos/pentoo:ro" "${image}" bash -c '
		set -e
		export FEATURES="-ipc-sandbox -network-sandbox -pid-sandbox -news"
		# the image has no /etc/portage/gnupg and nothing here syncs
		bash /var/db/repos/pentoo/pentoo/pentoo-core/files/pentoo-trust-helper
		emerge --quiet --oneshot --getbinpkg --usepkg --noreplace sys-power/acpid sys-power/power-profiles-daemon
		useradd -m tester
		passwd -d tester
		rm -rf /var/cache/binpkgs/* /var/cache/distfiles/*
		' > "${work}/prepare.log" 2>&1 || { tail -n 40 "${work}/prepare.log"; exit 2; }
	docker commit "${container}" "${rootfs}" >/dev/null
	docker rm "${container}" >/dev/null
fi

docker build --quiet --tag "${qemu}" - >/dev/null <<'DOCKERFILE'
FROM debian:trixie-slim
ENV LC_ALL=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends \
	e2fsprogs libarchive13t64 qemu-system-x86 && rm -rf /var/lib/apt/lists/*
DOCKERFILE

step "building the disk image"
# shellcheck disable=SC2016 # expanded in the container
nice docker run --name "${container}" --network none \
	-v "${modules}:/mnt/modules:ro" -v "${work}:/mnt/work:ro" \
	-e release="${modules##*/}" "${rootfs}" bash -c '
	set -e
	mkdir -p /lib/modules
	cp -a /mnt/modules "/lib/modules/${release}"
	install -m 0755 /mnt/work/test-init /mnt/work/test-report /
	echo "/dev/vda / ext4 defaults 0 1" > /etc/fstab
	'
docker export "${container}" | nice docker run --rm -i --network none --user "$(id -u):$(id -g)" \
	-v "${work}:/work" "${qemu}" mkfs.ext4 -q -d - /work/disk.img 12G

cp "${kernel}" "${work}/bzImage"

cat > "${work}/boot" <<'RUNNER'
#!/bin/bash
log=/work/$1.log
: > "${log}"
wait_for() {
	local i
	for ((i = 0; i < $2; i++)); do
		grep -q "$1" "${log}" && return 0
		sleep 1
	done
	return 1
}
{
	if wait_for TEST-READY 90; then
		echo system_powerdown
		echo TEST-PRESSED >> /work/$1.pressed
		wait_for 'reboot: Power down' 30 || true
	fi
	echo quit
} | qemu-system-x86_64 -M pc -accel kvm -cpu host -smp 2 -m 1536 -nic none \
	-display none -no-reboot -monitor stdio -serial "file:${log}" \
	-drive file=/work/disk.img,format=raw,if=virtio,snapshot=on \
	-kernel /work/bzImage \
	-append "root=/dev/vda rw console=tty0 console=ttyS0 init=/test-init testcase=$1" \
	> "/work/$1.monitor" 2>&1
RUNNER
chmod +x "${work}/boot"

cases=(elogind elogind-login elogind-off elogind-off-login acpid both none profiles)
step "booting ${#cases[@]} machines"
pids=()
for c in "${cases[@]}"; do
	nice docker run --rm --network none --cap-drop ALL --device /dev/kvm \
		--user "$(id -u):$(id -g)" --group-add "$(stat -c %g /dev/kvm)" \
		-v "${work}:/work" "${qemu}" /work/boot "${c}" &
	pids+=("$!")
done
wait "${pids[@]}" || true

fail=0
check() {
	if "${@:2}"; then
		echo "ok    $1"
	else
		echo "FAIL  $1"
		fail=1
	fi
}
has() { grep -q "$2" "${work}/$1.log"; }
# shellcheck disable=SC2329 # run by check
hasnt() { ! has "$@"; }

for c in "${cases[@]}"; do
	if ! has "${c}" TEST-READY; then
		check "${c}: booted" false
		tail -n 15 "${work}/${c}.log"
	fi
done
check "elogind: runs before the button is pressed" has elogind 'TEST-RUNNING elogind'
check "elogind: acpid isn't running" hasnt elogind 'TEST-RUNNING acpid'
check "elogind: nobody is logged in" hasnt elogind 'TEST-LOGGED-IN'
check "elogind: shuts down" has elogind 'reboot: Power down'
check "elogind-login: elogind has the user's session" has elogind-login 'TEST-SESSION USER=tester'
check "elogind-login: acpid isn't running" hasnt elogind-login 'TEST-RUNNING acpid'
check "elogind-login: shuts down" has elogind-login 'reboot: Power down'
check "acpid: elogind isn't running" hasnt acpid 'TEST-RUNNING elogind'
check "acpid: shuts down" has acpid 'reboot: Power down'
check "both: elogind and acpid are running" eval "has both 'TEST-RUNNING elogind' && has both 'TEST-RUNNING acpid'"
check "both: shuts down" has both 'reboot: Power down'
check "none: neither is running" hasnt none 'TEST-RUNNING \(elogind\|acpid\)'
check "none: the button was pressed" test -e "${work}/none.pressed"
check "none: keeps running" hasnt none 'reboot: Power down'
check "profiles: power-profiles-daemon runs" has profiles 'TEST-RUNNING power-profiles-daemon'
check "profiles: powerprofilesctl answers balanced" has profiles 'TEST-PROFILE balanced'
for c in elogind-off elogind-off-login; do
	if has "${c}" 'reboot: Power down'; then
		echo "note  ${c}: shuts down without elogind in a runlevel"
	else
		echo "note  ${c}: ignores the button"
	fi
done
exit "${fail}"
