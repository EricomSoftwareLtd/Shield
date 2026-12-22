# Ericom Shield (K8s) Readme

Welcome! This repository includes all the steps required to deploy Ericom Shield on Kubernetes

## Install Shield

Install Shield:

```bash
wget https://raw.githubusercontent.com/EricomSoftwareLtd/Shield/main/Kube/scripts/install-shield.sh
chmod +x ./install-shield.sh
sudo -E ./install-shield.sh -d --registry-user <USER> -p <PASSWORD> -l

```
`<USER>` and `<PASSWORD>` are your Ericom Shield registry (`registry.ericomcloud.net`) credentials, provided by Ericom.

Installation Process can take 10-30 minutes depending on the machine and the internet connection

Help:
```bash
sudo -E ./install-shield.sh
-l |--label: Set all labels on the created node  
--registry-user <USER>: Registry user for Shield (mandatory)  
-p |--registry-password <PASSWORD>: Registry password for Shield (mandatory)  
-v |--version <version-name>: Install a specific version (i.e. YY.MM.Build)
```

To connect to Rancher Admin Console, connect to the Host IP where the Admin is running and use port **8443**.  
To connect to Shield Admin Console, connect to the Host IP where the Admin is running and use port **30181**.  
To connect to Shield on the Proxy Port, connect to the Host IP where the Shield-Proxy Component is running on **3128** port.  
