#!/system/bin/sh

# Mounts a tmpfs over the APEX certificate store of the current mount namespace
# and fills it with the store staged by post-fs-data.sh.
#
# The staged directory is not bind-mounted directly: root-hiding tools
# (Magisk DenyList, Zygisk implementations) unmount every mount whose source
# lies under /data/adb/modules, which would drop AdGuard's certificate.

APEX_CERT_DIR=/apex/com.android.conscrypt/cacerts
MIRROR_DIR=${0%/*}/apex-cacerts

mount -t tmpfs tmpfs ${APEX_CERT_DIR} || exit 1

# Keep the staged ownership, mode and SELinux labels: a fresh tmpfs is labeled
# "tmpfs", which apps are not allowed to read certificates from.
if ! cp -a --preserve=motc ${MIRROR_DIR}/. ${APEX_CERT_DIR}; then
    # Never leave the namespace with an empty certificate store.
    umount ${APEX_CERT_DIR}
    exit 1
fi
