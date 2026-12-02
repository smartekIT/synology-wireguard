#!/bin/bash
# Validate running container environment and variables (IS_IN_CONTAINER, PACKAGE_ARCH, DSM_VER)
if [ -z ${IS_IN_CONTAINER+x} ]; then echo "Run inside a docker container" 1>&2; exit 1; fi
if [ -z ${PACKAGE_ARCH+x} ]; then echo "PACKAGE_ARCH undefined" 1>&2; exit 2; fi
if [ -z ${DSM_VER+x} ]; then echo "DSM_VER undefined" 1>&2; exit 3; fi

cd /
set -e

# Dynamically fetch latest WireGuard, WireGuard Tools, and Libmnl versions with fallbacks
export WIREGUARD_VERSION=$(wget -q https://zx2c4.com -O - | grep -oP '\/wireguard-linux-compat\/tag\/\?h=v\K[.0-9]*' | head -n 1)
export WIREGUARD_TOOLS_VERSION=$(wget -q https://zx2c4.com -O - | grep -oP '\/wireguard-tools\/tag\/\?h=v\K[.0-9]*' | head -n 1)
export LIBMNL_VERSION=$(wget -U "Mozilla/5.0" -q 'https://netfilter.org' -O - | grep -oP 'a href="libmnl-\K[0-9.]*' | head -n 1 | sed 's/.\{1\}$//')
export LIBMNL_VERSION="${LIBMNL_VERSION:-1.0.5}"

# Clone or update Synology pkgscripts-ng toolchain
if [[ ! -d /pkgscripts-ng ]] || [ -z "$(ls -A /pkgscripts-ng)" ]; then
    git clone -b DSM${DSM_VER} https://github.com
else
    cd /pkgscripts-ng && git pull origin && cd /
fi

# Configure DSM 7.0+ vs older DSM privilege and OS requirements
if [[ "$DSM_VER" =~ ^7\.[0-9]+$ ]]; then
    os_min_ver="7.0-40000"
    pkgscripts_args=""
    run_as="package"
    [[ "$PACKAGE_ARCH" =~ ^(kvmx64)$ ]] && export APPLY_SPINLOCK_PATCH=1
else
    os_min_ver="6.0-5941"
    run_as="root"
    pkgscripts_args="-S"
fi

package_dir=`dirname $0`
cp -p "$package_dir/template/INFO.sh" "$package_dir/INFO.sh" && sed -i "s/OS_MIN_VER/$os_min_ver/" "$package_dir/INFO.sh"
cp -p "$package_dir/template/conf/privilege" "$package_dir/conf/privilege" && sed -i "s/RUN_AS/$run_as/" "$package_dir/conf/privilege"
cp -p "$package_dir/template/SynoBuildConf/depends" "$package_dir/SynoBuildConf/depends" && sed -i "s/DSM_VER/$DSM_VER/" "$package_dir/SynoBuildConf/depends"

# Pre-download required source tarballs locally
wget -U "Mozilla/5.0" -q -N -P "$package_dir" "https://netfilter.org{LIBMNL_VERSION}.tar.bz2"
wget -q -N -P "$package_dir" "https://zx2c4.com{WIREGUARD_VERSION}.tar.xz"
wget -q -N -P "$package_dir" "https://zx2c4.com{WIREGUARD_TOOLS_VERSION}.tar.xz"

# Deploy environment toolchain and apply siphash / CA certificates workarounds
build_env="/build_env/ds.$PACKAGE_ARCH-$DSM_VER"
if [ ! -d "$build_env" ]; then
    if [ -f "/toolkit_tarballs/base_env-$DSM_VER.txz" ] && [ -f "/toolkit_tarballs/ds.$PACKAGE_ARCH-$DSM_VER.env.txz" ] && [ -f "/toolkit_tarballs/ds.$PACKAGE_ARCH-$DSM_VER.dev.txz" ]; then
        pkgscripts-ng/EnvDeploy -p $PACKAGE_ARCH -v $DSM_VER -t /toolkit_tarballs
    else
        pkgscripts-ng/EnvDeploy -p $PACKAGE_ARCH -v $DSM_VER
    fi

    case $PACKAGE_ARCH in
        avoton|armada38x|braswell|bromolow|grantley|monaco)
            find "$build_env/usr/local" -type f -iwholename "**/DSM-$DSM_VER/build/include/linux/siphash.h" -exec rm -v {} \;
        ;;
    esac

    cp /etc/ssl/certs/ca-certificates.crt "$build_env/etc/ssl/certs/"
    cat <<EOF >> "$build_env/etc/ssl/certs/ca-certificates.crt"
-----BEGIN CERTIFICATE-----
MIIDSjCCAjKgAwIBAgIQRK+wgNajJ7qJMDmGLvhAazANBgkqhkiG9w0BAQUFADA/
MSQwIgYDVQQKExtEaWdpdGFsIFNpZ25hdHVyZSBUcnVzdCBDby4xFzAVBgNVBAMT
DkRTVCBSb290IENBIFgzMB4XDTAwMDkzMDIxMTIxOVoXDTI0MDkzMDE4MTQwM1ow
PzEkMCIGA1UEChMbRGlnaXRhbCBTaWduYXR1cmUgVHJ1c3QgQ28uMRcwFQYDVQQD
Ew5EU1QgUm9vdCBDQSBYMzCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEB
AN+v6ZdQCINXtMxiZfaQguzH0yxrMMpb7NnDfcdAwRgUi+DoM3ZJKuM/IUmTrE4O
rz5Iy2Xu/NMhD2XSKtkyj4zl93ewEnu1lcCJo6m67XMuegwGMoOifooUMM0RoOEq
OLl5CjH9UL2AZd+3UWODyOKIYepLYYHsUmu5ouJLGiifSKOeDNoJjj4XLh7dIN9b
xiqKqy69cK3FCxolkHRyxXtqqzTWMIn/5WgTe1QLyNau7Fqckh49ZLOMxt+/yUFw
7BZy1SbsOFU5Q9D8/RhcQPGX69Wam40dutolucbY38EVAjqr2m7xPi71XAicPNaD
aeQQmxkqtilX4+U9m5/wAl0CAwEAAaNCMEAwDwYDVR0TAQH/BAUwAwEB/zAOBgNV
HQ8BAf8EBAMCAQYwHQYDVR0OBBYEFMSnsaR7LHH62+FLkHX/xBVghYkQMA0GCSqG
SIb3DQEBBQUAA4IBAQCjGiybFwBcqR7uKGY3Or+Dxz9LwwmglSBd49lZRNI+DT69
ikugdB/OEIKcdBodfpga3csTS7MgROSR6cz8faXbauX+5v3gTt23ADq1cEmv8uXr
AvHRAosZy5Q6XkjEGB5YGV8eAlrwDPGxrancWYaLbumR9YbK+rlmM6pZW87ipxZz
R8srzJmwN0jP41ZL9c8PDHIyh8bwRLtTcm1D9SZImlJnt1ir/md2cXjbDaJWFBM5
JDGFoqgCWjBH4d1QB7wCCZAA62RjYJsWvIjJEubSfZGL+T0yjWW06XyxV3bqxbYo
Ob8VZRzI9neWagqNdwvYkQsEjgfbKbYK7p2CNTUQ
-----END CERTIFICATE-----
EOF
fi

# Check architecture for memneq patch requirements
if [ -z ${APPLY_MEMNEQ_PATCH+x} ]; then
  source "/pkgscripts-ng/include/platform.$PACKAGE_ARCH"
  ToolChainSysRoot="${ToolChainSysRoot64:-$ToolChainSysRoot32}"
  if ! grep -q "int crypto_memneq" "$build_env/$ToolChainSysRoot/usr/lib/modules/DSM-$DSM_VER/build/include/crypto/algapi.h" || \
     (grep -q "#if defined(CONFIG_SYNO_BACKPORT_ARM_CRYPTO)" "$build_env/$ToolChainSysRoot/usr/lib/modules/DSM-$DSM_VER/build/include/crypto/algapi.h" && \
      ! grep -qx "CONFIG_SYNO_BACKPORT_ARM_CRYPTO=y" "$build_env/$ToolChainSysRoot/usr/lib/modules/DSM-$DSM_VER/build/.config"); then
    export APPLY_MEMNEQ_PATCH=1
  fi
fi

set +e

# Build WireGuard package
pkgscripts-ng/PkgCreate.py -p $PACKAGE_ARCH -v $DSM_VER ${pkgscripts_args} --build-opt=-J --print-log -c WireGuard
pkg_status=$?

# Cleanup temporary template configs and downloaded tarballs
rm -f "$package_dir/INFO.sh" "$package_dir/conf/privilege" "$package_dir/SynoBuildConf/depends"
rm -f "$package_dir/libmnl-${LIBMNL_VERSION}.tar.bz2" "$package_dir/wireguard-linux-compat-${WIREGUARD_VERSION}.tar.xz" "$package_dir/wireguard-tools-${WIREGUARD_TOOLS_VERSION}.tar.xz"

echo "Build log" && echo "=========" && cat "$build_env/logs.build" && echo
echo "Install log" && echo "===========" && cat "$build_env/logs.install" && echo

exit $pkg_status
