#!/bin/sh
# Runs before parse-keydev (10) and parse-crypt (30), which read the rd.luks
# options this writes to /etc/cmdline.d.

command -v getarg > /dev/null || . /lib/dracut-lib.sh

crypt_root=$(getarg crypt_root=)
root_key=$(getarg root_key=)
root_keydev=$(getarg root_keydev=)
real_root=$(getarg real_root=)

if [ -n "$crypt_root" ] && [ -n "$root_key" ] && [ -n "$root_keydev" ] && [ -z "$(getarg rd.luks.key=)" ]; then
    uuid=${crypt_root#UUID=}
    {
        case " $(getargs rd.luks.uuid=) " in
            *" luks-$uuid "* | *" $uuid "*) ;;
            *) echo "rd.luks.uuid=luks-$uuid" ;;
        esac
        case $real_root in
            /dev/mapper/*) echo "rd.luks.name=$uuid=${real_root#/dev/mapper/}" ;;
        esac
        echo "rd.luks.key=$root_key:$root_keydev:$crypt_root"
        [ -z "$(getarg root=)" ] && [ -n "$real_root" ] && echo "root=$real_root"
    } > /etc/cmdline.d/05-pentoo-genkernel-crypt.conf
    info "pentoo-genkernel-crypt: $(tr '\n' ' ' < /etc/cmdline.d/05-pentoo-genkernel-crypt.conf)"
fi
