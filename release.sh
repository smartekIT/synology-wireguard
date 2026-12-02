#!/bin/bash
#VERSIONS=(6.2 7.0 7.1 7.2 7.3 7.4)
# build only for v7.4
VERSIONS=(7.4)
ARCHS=(
    "apollolake"
    "armada37xx"
    "armada38x"
    "avoton"
    "braswell"
    "broadwell"
    "broadwellnk"
    "bromolow"
    "cedarview"
    "denverton"
    "geminilake"
    "grantley"
    "kvmx64"
    "monaco"
    "purley"
    "r1000"
    "rtd1296"
    "rtd1619b"
    "v1000"
)

set -e

# Check that we are running as root
if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root"
    exit 1
fi

SYNO_HOST="global.synologydownload.com"
mkdir -p toolkit_tarballs

# Download all necessary tarballs before calling into the docker containers.
echo "Downloading environment tarballs"
for ver in "${VERSIONS[@]}"; do
    url_base="https://${SYNO_HOST}/download/ToolChain/toolkit/$ver"
    pushd toolkit_tarballs/ > /dev/null

    if [ ! -f "base_env-$ver.txz" ]; then
        wget --show-progress "$url_base/base/base_env-$ver.txz"
    fi

    for arch in "${ARCHS[@]}"; do
        # Skip unsupported DSM/arch combinations
        if [[ "$ver" =~ ^7\. ]] && [[ "$arch" == "cedarview" ]]; then
            continue
        fi
        if [[ "$ver" == "6.2" ]] && [[ "$arch" =~ ^(r1000|rtd1619b|v1000)$ ]]; then
            continue
        fi

        if [ ! -f "ds.$arch-$ver.dev.txz" ]; then
            wget --show-progress "$url_base/$arch/ds.$arch-$ver.dev.txz"
        fi
        if [ ! -f "ds.$arch-$ver.env.txz" ]; then
            wget --show-progress "$url_base/$arch/ds.$arch-$ver.env.txz"
        fi
    done
    popd > /dev/null
done

# Ensure that we are using an up to date docker image
docker build -t synobuild .

for ver in "${VERSIONS[@]}"; do
    # Create release directory if needed
    mkdir -p "target/$ver"

    for arch in "${ARCHS[@]}"; do
        # Skip unsupported DSM/arch combinations
        if [[ "$ver" =~ ^7\. ]] && [[ "$arch" == "cedarview" ]]; then
            continue
        fi
        if [[ "$ver" == "6.2" ]] && [[ "$arch" =~ ^(r1000|rtd1619b|v1000)$ ]]; then
            continue
        fi

        echo "Building '$arch' for DSM $ver"

        # Remove old artifact directory
        if [ -d artifacts/ ]; then
            rm -rf artifacts/
        fi

        docker run \
            --rm \
            --privileged \
            --env PACKAGE_ARCH="$arch" \
            --env DSM_VER="$ver" \
            -v "$(pwd)/artifacts:/result_spk" \
            -v "$(pwd)/toolkit_tarballs:/toolkit_tarballs" \
            synobuild

        for spk in artifacts/WireGuard-*/*.spk; do
            mv "$spk" "target/$ver/$(basename "${spk%.spk}")_DSM${ver}.spk"
        done
    done
done

# Clean up artifact directory
if [ -d artifacts/ ]; then
    rm -rf artifacts/
fi

# Change permissions of the target directory to match the local user if called
# using sudo
if [ ! -z ${SUDO_USER+x} ]; then
    chown "$SUDO_USER:$SUDO_USER" -R target/
fi
