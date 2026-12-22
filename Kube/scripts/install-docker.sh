#!/bin/bash
############################################
#####   Ericom Shield Installer:Docker #####
#######################################BH###
APP="docker"
APP_BIN="/usr/bin/docker"
ES_FORCE=false

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

# sudo resets the environment, so pass the non-interactive settings explicitly
apt_get() {
    sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get "$@"
}

usage() {
    echo " Usage: $0 [-f|--force] [--print-app-version]"
}

source /etc/os-release
IFS=. read major_version minor_version <<<"${VERSION_ID}"

# Docker version per Ubuntu release, the same as shield-prepare-servers installs
if [ "${ID}" != "ubuntu" ] || [ "${major_version}" -lt 20 ]; then
    APP_VERSION="19.03"
elif [ "${major_version}" -lt 24 ]; then
    APP_VERSION="23.0" # 20.04, 22.04
elif [ "${major_version}" -lt 26 ]; then
    APP_VERSION="26.1" # 24.04
else
    APP_VERSION="29.3" # 26.04
fi
DEB_APP_VERSION="5:$APP_VERSION"

while [ $# -ne 0 ]; do
    arg="$1"
    case "$arg" in
    -f | --force)
        ES_FORCE=true
        ;;
    --print-app-version)
        echo "${APP_VERSION}"
        exit
        ;;
    -h | --help)
        usage
        exit
        ;;
    esac
    shift
done

# The option for waiting for locks exists only from 20.04
waitForLock=""
if [ "${major_version}" -gt 20 ] || { [ "${major_version}" -eq 20 ] && [ "${minor_version#0}" -ge 4 ]; }; then
    waitForLock='-o DPkg::Lock::Timeout=300'
else
    echo "Ubuntu version is older than 20.04."
fi

# Without Docker's apt repository a clean Ubuntu only offers 'docker.io', not 'docker-ce'
setup_docker_repo() {
    command -v apt-get >/dev/null 2>&1 || return 0
    # a second entry for the same repository makes apt fail
    if grep -rqs "download.docker.com" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
        return 0
    fi
    echo "Configuring Docker official apt repository for ${ID} ${VERSION_CODENAME} ..."
    apt_get ${waitForLock} update || return $?
    apt_get ${waitForLock} -y install ca-certificates curl gnupg || return $?
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc || return $?
    sudo chmod a+r /etc/apt/keyrings/docker.asc
    local arch
    arch="$(dpkg --print-architecture)"
    echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${VERSION_CODENAME} stable" |
        sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    apt_get ${waitForLock} update || return $?
}

# newest package version matching DEB_APP_VERSION, or the newest available
resolve_docker_pkg_version() {
    local pkg="$1"
    local match
    match="$(apt-cache madison "$pkg" 2>/dev/null | awk '{print $3}' | grep -E "^${DEB_APP_VERSION//./\\.}\." | head -1)"
    if [ -z "$match" ]; then
        match="$(apt-cache madison "$pkg" 2>/dev/null | awk '{print $3}' | head -1)"
    fi
    echo "$match"
}

installed_version() {
    "$APP_BIN" version --format '{{.Server.Version}}' 2>/dev/null || "$APP_BIN" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
}

if [ ! -x "$APP_BIN" ] || [[ "$(installed_version)" != "$APP_VERSION".* ]] || [ "$ES_FORCE" = true ]; then
    echo "Installing $APP $APP_VERSION ..."
    setup_docker_repo || exit $?
    if [ -z "$(apt-cache search --names-only '^docker-ce$')" ]; then
        DOCKER_SCRIPT_URL="https://releases.rancher.com/install-docker/$APP_VERSION.sh"
        curl -LJ --progress-bar $DOCKER_SCRIPT_URL | sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a sh
    else
        apt_get ${waitForLock} update || exit $?
        apt_get ${waitForLock} -y install software-properties-common || exit $?
        sudo add-apt-repository -y universe || exit $?
        apt_get ${waitForLock} update || exit $?
        apt_get ${waitForLock} -y purge docker.io containerd || exit $?
        sudo apt-mark unhold docker-ce
        DOCKER_CE_VERSION="$(resolve_docker_pkg_version docker-ce)"
        DOCKER_CE_CLI_VERSION="$(resolve_docker_pkg_version docker-ce-cli)"
        if [ -n "$DOCKER_CE_VERSION" ] && [ -n "$DOCKER_CE_CLI_VERSION" ]; then
            echo "Installing docker-ce=${DOCKER_CE_VERSION} docker-ce-cli=${DOCKER_CE_CLI_VERSION}"
            apt_get ${waitForLock} install --allow-downgrades -y "docker-ce=${DOCKER_CE_VERSION}" "docker-ce-cli=${DOCKER_CE_CLI_VERSION}" "containerd.io" "docker-buildx-plugin" "docker-compose-plugin" || exit $?
        else
            echo "No matching docker-ce version found in repo, installing latest available"
            apt_get ${waitForLock} install -y "docker-ce" "docker-ce-cli" "containerd.io" "docker-buildx-plugin" "docker-compose-plugin" || exit $?
        fi
    fi
    sudo apt-mark hold docker-ce
    sudo systemctl enable --now docker || exit $?
    if [ "$(id -u)" -eq 0 ]; then
        DOCKER_GROUP_USER="${SUDO_USER:-$(stat -c '%U' "$HOME")}"
        sudo usermod -aG docker "$DOCKER_GROUP_USER"
    else
        sudo usermod -aG docker "$USER"
    fi
    echo "Done!"
else
    echo "$APP is already installed"
fi
