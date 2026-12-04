#!/system/bin/sh

# Usage: mount-cacerts.sh [PID...]
#
# Mounts AdGuard's certificate store over the APEX store of the current mount
# namespace (if missing) and shares that same store with the mount namespaces
# of the given PIDs. Expected to run in init's mount namespace.
#
# The store is a tmpfs rather than a bind mount of the staged directory:
# root-hiding tools (Magisk DenyList, Zygisk implementations) unmount every
# mount whose source lies under /data/adb/modules.

MODDIR=${0%/*}
AG_CERT_HASH=0f4ed297
APEX_CERT_DIR=/apex/com.android.conscrypt/cacerts
MIRROR_DIR=${MODDIR}/apex-cacerts
STAGE_DIR=${MODDIR}/apex-cacerts-stage

has_mount() {
    grep -Fq " $2 " "/proc/$1/mountinfo" 2>/dev/null
}

if ! has_mount $$ ${APEX_CERT_DIR}; then
    mount -t tmpfs tmpfs ${APEX_CERT_DIR} || exit 1

    # Keep the staged ownership, mode and SELinux labels: a fresh tmpfs is
    # labeled "tmpfs", which apps are not allowed to read certificates from.
    if ! cp -a --preserve=motc ${MIRROR_DIR}/. ${APEX_CERT_DIR}; then
        # Never leave a namespace with an empty certificate store.
        umount ${APEX_CERT_DIR}
        exit 1
    fi
fi

pids=""
for pid in "$@"; do
    has_mount ${pid} ${APEX_CERT_DIR} || pids="${pids} ${pid}"
done
[ -n "${pids}" ] || exit 0

# A bind mount cannot take its source from another mount namespace, but mounts
# on /data propagate from init's namespace into zygote's and apps' ones.
# Expose the store there for the duration of the injection so that every
# namespace shares this tmpfs instead of getting its own copy. If this fails,
# every namespace below falls back to its own copy.
mkdir -p ${STAGE_DIR} && mount --bind ${APEX_CERT_DIR} ${STAGE_DIR}

for pid in ${pids}; do
    has_mount ${pid} ${APEX_CERT_DIR} && continue

    # Bind from inside the verified stage: the working directory pins that
    # mount, so if the stage does not reach the namespace or gets unmounted
    # meanwhile (e.g. by a root-hiding tool), the bind fails instead of
    # exposing the empty directory. In that case, re-run this script without
    # PIDs inside the namespace to fill a separate tmpfs there.
    nsenter --mount=/proc/${pid}/ns/mnt -- /system/bin/sh -c \
        "cd ${STAGE_DIR} && [ -f ${AG_CERT_HASH}.0 ] && mount --bind . ${APEX_CERT_DIR}" \
        || nsenter --mount=/proc/${pid}/ns/mnt -- /system/bin/sh $0 \
        || echo "Failed to inject certificate store into PID ${pid}"
done

umount ${STAGE_DIR} 2>/dev/null
rmdir ${STAGE_DIR} 2>/dev/null
exit 0
