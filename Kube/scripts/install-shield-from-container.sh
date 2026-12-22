#!/bin/bash
############################################
#####   Ericom Shield Install In Docker  ###
#######################################BH###

ES_PATH="$HOME/ericomshield"
NOT_FOUND_STR="404: Not Found"
LOGFILE="$ES_PATH/ericomshield.log"
ES_repo_docker="https://raw.githubusercontent.com/EricomSoftwareLtd/Shield/main/Kube/scripts/install-docker.sh"
ES_file_docker="install-docker.sh"
ES_repo_versions="https://raw.githubusercontent.com/EricomSoftwareLtd/Shield/main/Shield-Releases.txt"
ES_repo_versions_file="shield-releases.txt"
ES_REGISTRY="registry.ericomcloud.net"
ES_IMAGES_REPO="$ES_REGISTRY/axmubmwqex9n/securebrowsing"
DOCKER_USER=""
PASSWORD=""
DOCKER_LOGIN_FILE="$HOME/.docker/config.json"
SHIELD_CLI='shield-cli'
SHIELD_CMD="/usr/bin/$SHIELD_CLI"
VERSION="latest"
ES_VERSION_FILE="$ES_PATH/.esversion"
ES_file_install_shield_local="install-shield-local.sh"
ES_file_prepare_servers="shield-prepare-servers"
ES_OFFLINE="false"

# downloaded on its own by install-shield.sh, so it must not depend on other files
log_message() {
    local PREV_RET_CODE=$?
    echo "$@"
    if [ -f "$LOGFILE" ]; then
        echo "$(LC_ALL=C date): $@" >>"$LOGFILE"
        if ((PREV_RET_CODE != 0)); then
            return 1
        fi
    fi
    return 0
}

usage() {
    if ! [[ $0 != "$BASH_SOURCE" ]]; then
        CMD=$(ps -o comm= $PPID)
    else
        CMD=$0
    fi
    #these ones are un-documented: [-d|--dev] [-s|--staging] [-O|Offline]
    echo
    echo " Usage: "
    echo "$CMD --registry-user <USER> --registry-password <PASSWORD> [-v|--version <version-name>] [-r|--releases] [--registry <Shield-Registry-IP:Port>] [-n|--namespace <NAMESPACE> (<NAMESPACE>)] [-l|--label] [-h|--help]"

    if [ "-$1" = "-h" ]; then
        echo
        echo "   --registry-user <USER>             Registry user provided by Ericom (mandatory)"
        echo "   -p, --registry-password <PASSWORD> Registry password provided by Ericom ($ES_REGISTRY) (mandatory)"
        echo "   -v                                 Install a specific version (e.g. Rel-20.05.649)"
        echo "   -r                                 List the last 3 official Releases"
        echo "   --registry <IP:Port>               Offline Registry"
        echo "   -n <NS> [NS]                       Install specific Namespace(s)"
        echo "                                      Namespaces: shield-management, shield-proxy, shield-farm, shield-elk"
        echo "   -l                                 Set Label(s) on the node"
        echo "   -h                                 Display this message"
    fi
    echo
}

#Check if we are root
if ((EUID != 0)); then
    usage
    echo " Please run it as Root"
    echo "sudo -E $0 $@"
    exit
fi

# Create the Ericom empty dir if necessary
if [ ! -d $ES_PATH ]; then
    mkdir -p $ES_PATH
    chmod 0755 $ES_PATH
fi

cd "$ES_PATH" || exit 1

# Log the command line with the password value masked
LOG_ARGS=()
MASK_NEXT="false"
for LOG_ARG in "$@"; do
    if [ "$MASK_NEXT" = "true" ]; then
        LOG_ARGS+=("********")
        MASK_NEXT="false"
        continue
    fi
    case "$LOG_ARG" in
    -p | --registry-password)
        MASK_NEXT="true"
        LOG_ARGS+=("$LOG_ARG")
        ;;
    --registry-password=*)
        LOG_ARGS+=("--registry-password=********")
        ;;
    -p?*)
        LOG_ARGS+=("-p********")
        ;;
    *)
        LOG_ARGS+=("$LOG_ARG")
        ;;
    esac
done
log_message "********    $0 ${LOG_ARGS[*]}"

# download TO (local-file) FROM (remote-url)
# [+x] chmod executable
download_and_check() {
    curl -sL -S -o "$1" "$2"
    if [ ! -f "$1" ] || [ $(grep -c -x "$NOT_FOUND_STR" "$1") -ge 1 ]; then
        log_message "Error: cannot download "$2", exiting"
        exit 1
    fi
    if [ "$3a" = "+xa" ]; then
        chmod +x "$1"
    fi
}

list_versions() {
    echo "Getting $ES_repo_versions"
    download_and_check $ES_repo_versions_file $ES_repo_versions

    if [ ! -z "$1" ]; then
        OPTION="$1"
    fi

    while [ -z "$OPTION" ]; do
        cat $ES_repo_versions_file | cut -d':' -f1 | grep -v Dev | grep -v Staging
        read -p "Please select the Release you want to install/update (1-3):" choice
        case "$choice" in
        "1" | "latest")
            echo 'latest'
            OPTION="1)"
            break
            ;;
        "2")
            echo "2."
            OPTION="2)"
            break
            ;;
        "3")
            echo "3."
            OPTION="3)"
            break
            ;;
        *)
            echo "Error: Not a valid option, exiting"
            exit
            ;;
        esac
    done
    grep "$OPTION" $ES_repo_versions_file
    VERSION=$(grep "$OPTION" $ES_repo_versions_file | cut -d':' -f2)
    if [ -z "$VERSION" ]; then
        log_message "Cannot find Version, exiting"
        exit 1
    fi
    echo -n $VERSION >"$ES_VERSION_FILE"
}

args="$@"

while [ $# -ne 0 ]; do
    arg="$1"
    case "$arg" in
    --registry-user)
        shift
        DOCKER_USER="$1"
        ;;
    -p | --registry-password)
        shift
        PASSWORD="$1"
        ;;
    -v | --version)
        shift
        echo -n "$1" >"$ES_VERSION_FILE"
        ;;
    -d | --dev) # Dev Channel
        list_versions "Dev"
        ;;
    -s | --staging) # Staging Channel
        list_versions "Staging"
        ;;
    -r | --releases) # List the official releases
        list_versions
        ;;
    -O | --Offline) # Offline Mode
        ES_OFFLINE="true"
        ;;
    --registry) # Specify Offline Registry address and port
        shift
        export ES_OFFLINE_REGISTRY="$1"
        ES_OFFLINE="true"
        ;;
    -h | --help)
        usage "h"
        exit
        ;;
    esac
    shift
done

if [ ! -z "$ES_OFFLINE_REGISTRY" ]; then
    ES_OFFLINE_REGISTRY_PREFIX="$ES_OFFLINE_REGISTRY/"
fi

#check if there is a version to use
if [ -f "$ES_VERSION_FILE" ]; then
    VERSION=$(cat "$ES_VERSION_FILE")
fi

#if version = latest check what is the latest
if [ $VERSION = "latest" ]; then
    list_versions "latest"
fi
echo "Version:" "$VERSION"

# docker may keep the credentials in a credential helper ("credsStore")
registry_logged_in() {
    [ -f "$DOCKER_LOGIN_FILE" ] && grep -q "\"$ES_REGISTRY\"" "$DOCKER_LOGIN_FILE" && grep -qE '"auth"|"credsStore"' "$DOCKER_LOGIN_FILE"
}
# Require registry user and password if Not working with Offline Registry and if Docker is not logged in
if [ -z "$ES_OFFLINE_REGISTRY" ] && { [ "$PASSWORD" == "" ] || [ -z "$DOCKER_USER" ]; }; then
    if ! registry_logged_in; then
        echo " Error: Registry user (--registry-user) and password (--registry-password) are mandatory"
        usage
        exit 1
    else
        echo "Already logged in"
    fi
fi

# $ES_REGISTRY resolves (latency based DNS) to one of several regional registry proxies, and a registry
# token is valid only in the region that issued it. Pin the name to one address in /etc/hosts so all pulls
# from this host reach the same region ("Unable to verify the JWT token" otherwise).
# The pin is refreshed on every run; an entry added by the user (without the marker) is left alone.
pin_registry_address() {
    local marker="# shield-registry-pin" name="${ES_REGISTRY//./\\.}" ip
    if [ "${ES_REGISTRY_PIN:-true}" != "true" ]; then
        return 0
    fi
    # rewrite in place (not sed -i): /etc/hosts can be a bind mount that cannot be replaced
    local hosts
    hosts="$(grep -vE "[[:space:]]${name}[[:space:]]*${marker}\$" /etc/hosts || :)"
    printf '%s\n' "$hosts" >/etc/hosts
    if grep -qE "^[^#]*[[:space:]]${name}([[:space:]]|\$)" /etc/hosts; then
        echo "$ES_REGISTRY is already set in /etc/hosts, not pinning it"
        return 0
    fi
    ip="$(getent ahostsv4 "$ES_REGISTRY" | awk 'NR==1 {print $1}')"
    if [ -z "$ip" ]; then
        log_message "Warning: cannot resolve $ES_REGISTRY, not pinning it in /etc/hosts" || :
        return 0
    fi
    echo "$ip $ES_REGISTRY $marker" >>/etc/hosts
    log_message "Pinned $ES_REGISTRY to $ip in /etc/hosts" || :
}

docker_login() {
    if ! registry_logged_in; then
        echo "docker login $ES_REGISTRY" $DOCKER_USER
        if echo "$PASSWORD" | docker login "$ES_REGISTRY" --username=$DOCKER_USER --password-stdin; then
            echo "Login Succeeded!"
        else
            log_message "Cannot Login to docker, exiting"
            exit -1
        fi
    fi
}

if [ ! -x "/usr/bin/docker" ]; then
    if [ ! -z "$ES_OFFLINE_REGISTRY" ] || [ $ES_OFFLINE = "true" ]; then
        log_message "*************** Offline Deployment and Docker is not installed, Exiting!"
        echo " Please run shield-prepare-servers from the registry node"
        exit 1
    fi
    download_and_check "$ES_file_docker" "$ES_repo_docker" "+x"
    log_message "***************     Installing Docker"
    if ! source "./$ES_file_docker"; then
        log_message "*************** $ES_file_docker Failed, Exiting!"
        exit 1
    fi
fi

DOCKER_GID=$(getent group docker | awk -F: '{print $3}')

if [ -z "$ES_OFFLINE_REGISTRY" ]; then
    if [ $ES_OFFLINE = "false" ]; then
        pin_registry_address
        docker_login
    fi
else
    if [ ! -d /etc/docker ]; then
        mkdir /etc/docker
    fi
    cat >/etc/docker/daemon.json <<EOF
{
  "insecure-registries": ["$ES_OFFLINE_REGISTRY"],
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "10" 
  }
}
EOF
    systemctl reload docker
fi

if [ $ES_OFFLINE = "false" ] || [ ! -z "${ES_OFFLINE_REGISTRY_PREFIX}" ]; then
    docker image pull "${ES_OFFLINE_REGISTRY_PREFIX}${ES_IMAGES_REPO}/es-shield-cli:$VERSION"
fi
if [ $(docker image ls | grep -c $VERSION) -lt 1 ]; then
    echo
    echo "Error: Cannot Pull Docker image es-shield-cli: $VERSION"
    echo "  Verify the version exists and the registry user and password are correct "
    exit 1
fi

DOCKER_BIN=$(which docker)
SHIELD_CLI_DOCKER_CMD="sudo docker run --rm -it --privileged \
                  -v $HOME/.kube:/home/ericom/.kube \
                  -v /var/run/docker.sock:/var/run/docker.sock \
                  -v $DOCKER_BIN:/usr/bin/docker --user 1000:$DOCKER_GID ${ES_OFFLINE_REGISTRY_PREFIX}${ES_IMAGES_REPO}/es-shield-cli:$VERSION bash"

echo "$SHIELD_CLI_DOCKER_CMD" >$SHIELD_CMD
chmod +x $SHIELD_CMD

SHIELD_DOCKER_CMD="docker run --rm -d -it --name shield-cli --privileged \
                  -v $HOME/.kube:/home/ericom/.kube \
                  -v /var/run/docker.sock:/var/run/docker.sock \
                  -v $DOCKER_BIN:/usr/bin/docker --user 1000:$DOCKER_GID ${ES_OFFLINE_REGISTRY_PREFIX}${ES_IMAGES_REPO}/es-shield-cli:$VERSION bash"

if [ $(docker ps -a | grep -c shield-cli) -ge 1 ]; then
    # Remove running container
    docker rm -f shield-cli
fi
# Running (new) container
$SHIELD_DOCKER_CMD $@

cd "$HOME"

# if shield-repo is already under shield folder => Rename it
if [ -d $ES_PATH/shield ]; then
    # remove the old old one
    rm -rf $ES_PATH/shield-old
    #move the current one to old
    mv $ES_PATH/shield $ES_PATH/shield-old
fi

if [ "$(ls $ES_PATH/*.yaml 2>/dev/null | wc -l)" -ge "1" ]; then
    echo "Keeping Custom Yaml"
    mkdir -p /tmp/yaml
    mv $ES_PATH/*.yaml /tmp/yaml/
    docker cp shield-cli:/home/ericom/ericomshield .
    mv /tmp/yaml/*.yaml $ES_PATH
else
    docker cp shield-cli:/home/ericom/ericomshield .
fi

docker cp shield-cli:/usr/bin/kubectl /usr/local/bin/
docker cp shield-cli:/usr/bin/helm /usr/local/bin/
docker cp shield-cli:/usr/bin/rancher /usr/local/bin/

export PATH="/usr/local/bin:$PATH"

cd "$ES_PATH"

if [ ! -z "$ES_OFFLINE_REGISTRY" ]; then
    if ! ./$ES_file_prepare_servers add-registry "$ES_OFFLINE_REGISTRY" ./shield; then
        log_message "Error: cannot set Offline Registry $ES_OFFLINE_REGISTRY in the Shield chart, exiting"
        docker rm -f shield-cli >/dev/null 2>&1
        exit 1
    fi
fi

"./$ES_file_install_shield_local" $args

docker rm -f shield-cli

chown -R --reference="$HOME" "$HOME" || :
