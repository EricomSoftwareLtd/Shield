#!/bin/bash
############################################
#####   Ericom Shield: Install Shield  #####
#######################################BH###

ES_OFFLINE="false"
FILE_SERVER="https://raw.githubusercontent.com/EricomSoftwareLtd/Shield/main/Kube/scripts"
REGISTRY_FILE_SERVER_PORT=85
ES_FORCE_INSTALL="false"

if ((EUID != 0)); then
    echo " Please run it as Root"
    echo "sudo -E $0 $@"
    exit
fi

ARGS=("$@")

while [ $# -ne 0 ]; do
    arg="$1"
    case "$arg" in
    --registry)
        shift
        export ES_OFFLINE_REGISTRY="$1"
        FILE_SERVER="$(echo $ES_OFFLINE_REGISTRY | cut -d ":" -f1):$REGISTRY_FILE_SERVER_PORT"
        FILE_SERVER="http://$FILE_SERVER/ericomshield"
        ;;
    -O | --Offline)
        ES_OFFLINE="true"
        ;;
    -f | --force)
        ES_FORCE_INSTALL="true"
        ;;
    esac
    shift
done

if [ "$HOME" = "/root" ]; then
    echo "WARNING: you are installing Shield to the /root directory!"
    echo "Shield is supposed to be installed elsewhere (usually in /home/ericom)."
    echo "Probably you need to run sudo -E instead of sudo."
    if [ "$ES_FORCE_INSTALL" = "true" ]; then
        echo "--force has been specified, continuing anyway..."
    else
        echo "Exiting... Use -f or --force to override."
        exit 1
    fi
fi

if [ $ES_OFFLINE = "false" ]; then
    if ! wget "$FILE_SERVER/install-shield-from-container.sh" --tries 3 -O install-shield-from-container-new.sh; then
        rm -f install-shield-from-container-new.sh
        if [ -f install-shield-from-container.sh ]; then
            ARGS+=("-O")
        else
            echo
            echo " Cannot Download $FILE_SERVER/install-shield-from-container.sh"
            echo " Make sure you are connected to the internet or the Offline Registry is available"
            echo
            echo "*************** Installation Failed, Exiting!"
            echo

            exit 1
        fi
    else
        mv install-shield-from-container-new.sh install-shield-from-container.sh
    fi
fi

chmod +x install-shield-from-container.sh

if ! bash ./install-shield-from-container.sh "${ARGS[@]}"; then
    echo
    echo "*************** Installation Failed, Exiting!"
    echo
    echo "Make sure you are using the right registry user and password (--registry-user, --registry-password)!"
    exit 1
fi

exit
