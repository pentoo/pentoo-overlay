#!/bin/bash
# Unlocks a root that pentoo-installer set up for genkernel's initramfs: a LUKS
# volume whose key is a GPG-encrypted file on /boot, given as crypt_root=,
# root_key=, root_keydev= and real_root= on the kernel command line.

check() {
    [[ $hostonly ]] || return 255
    grep -qs -w -e 'crypt_root=[^ ]*' /proc/cmdline "${dracutsysrootdir-}"/etc/default/grub && return 0
    return 255
}

depends() {
    echo crypt crypt-gpg
}

install() {
    inst_hook cmdline 05 "$moddir/parse-genkernel-crypt.sh"
}
