#!/bin/bash
HostName=
Organization=
DeviceSecret=""
GUID=$(cat /proc/sys/kernel/random/uuid)
UpdatePackagePath=""
InstallDir="/usr/local/bin/__BRAND_SLUG__"

apt-get update
apt-get -y install curl

ETag=$(curl --head $HostName/Content/__BRAND_SLUG__-Linux.zip | grep -i "etag" | cut -d' ' -f 2)
LogPath="/var/log/__BRAND_UNIX__/Agent_Install.log"

mkdir -p /var/log/__BRAND_UNIX__
Args=( "$@" )
ArgLength=${#Args[@]}

for (( i=0; i<${ArgLength}; i+=2 ));
do
    if [ "${Args[$i]}" = "--uninstall" ]; then
        systemctl stop __BRAND_UNIX__-agent
        rm -r -f $InstallDir
        rm -f /etc/systemd/system/__BRAND_UNIX__-agent.service
        systemctl daemon-reload
        exit
    elif [ "${Args[$i]}" = "--path" ]; then
        UpdatePackagePath="${Args[$i+1]}"
    fi
done

if [ -z "$ETag" ]; then
    echo  "ETag is empty.  Aborting install." | tee -a $LogPath
    exit 1
fi

apt-get -y install wget

apt-get -y install libx11-dev
apt-get -y install libxrandr-dev
apt-get -y install unzip
apt-get -y install libc6-dev
apt-get -y install libxtst-dev
apt-get -y install xclip
apt-get -y install jq


if [ -f "$InstallDir/ConnectionInfo.json" ]; then
    SavedGUID=`cat "$InstallDir/ConnectionInfo.json" | jq -r '.DeviceID'`
    DeviceSecret=$(jq -r '.DeviceSecret // empty' "$InstallDir/ConnectionInfo.json")
     if [[ "$SavedGUID" != "null" && -n "$SavedGUID" ]]; then
        GUID="$SavedGUID"
    fi
fi

rm -r -f $InstallDir
rm -f /etc/systemd/system/__BRAND_UNIX__-agent.service

mkdir -p $InstallDir

if [ -z "$UpdatePackagePath" ]; then
    echo  "Downloading client." | tee -a $LogPath
    wget -q -O /tmp/__BRAND_SLUG__-Linux.zip $HostName/Content/__BRAND_SLUG__-Linux.zip
else
    echo  "Copying install files." | tee -a $LogPath
    cp "$UpdatePackagePath" /tmp/__BRAND_SLUG__-Linux.zip
    rm -f "$UpdatePackagePath"
fi

unzip -o /tmp/__BRAND_SLUG__-Linux.zip -d $InstallDir
rm -f /tmp/__BRAND_SLUG__-Linux.zip
chmod +x $InstallDir/__BRAND_SLUG___Agent
chmod +x $InstallDir/Desktop/__BRAND_SLUG___Desktop


connectionInfo="{
    \"DeviceID\":\"$GUID\", 
    \"Host\":\"$HostName\",
    \"OrganizationID\": \"$Organization\",
    \"ServerVerificationToken\":\"\",
    \"DeviceSecret\":\"$DeviceSecret\"
}"

umask 077
echo "$connectionInfo" > $InstallDir/ConnectionInfo.json
chmod 600 $InstallDir/ConnectionInfo.json
umask 022

curl --head $HostName/Content/__BRAND_SLUG__-Linux.zip | grep -i "etag" | cut -d' ' -f 2 > $InstallDir/etag.txt

echo Creating service. | tee -a $LogPath

serviceConfig="[Unit]
Description=The __BRAND_NAME__ agent used for remote access.

[Service]
WorkingDirectory=$InstallDir
ExecStart=$InstallDir/__BRAND_SLUG___Agent
Restart=always
StartLimitIntervalSec=0
RestartSec=10

[Install]
WantedBy=graphical.target"

echo "$serviceConfig" > /etc/systemd/system/__BRAND_UNIX__-agent.service

systemctl enable __BRAND_UNIX__-agent
systemctl restart __BRAND_UNIX__-agent

echo Install complete. | tee -a $LogPath
