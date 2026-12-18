#!/bin/bash

HostName=
Organization=
DeviceSecret=""
GUID="$(uuidgen)"
UpdatePackagePath=""
InstallDir="/usr/local/bin/__BRAND_SLUG__"
ETag=$(curl --head $HostName/Content/__BRAND_SLUG__-MacOS-arm64.zip | grep -i "etag" | cut -d' ' -f 2)
LogPath="/var/log/__BRAND_UNIX__/Agent_Install.log"

mkdir -p /var/log/__BRAND_UNIX__

Args=( "$@" )
ArgLength=${#Args[@]}

for (( i=0; i<${ArgLength}; i+=2 ));
do
    if [ "${Args[$i]}" = "--uninstall" ]; then
        sudo launchctl bootout system /Library/LaunchDaemons/__BRAND_UNIX__-agent.plist
        rm -r -f $InstallDir/
        rm -f /Library/LaunchDaemons/__BRAND_UNIX__-agent.plist
        exit
    elif [ "${Args[$i]}" = "--path" ]; then
        UpdatePackagePath="${Args[$i+1]}"
    fi
done

if [ -z "$ETag" ]; then
    echo  "ETag is empty.  Aborting install." | tee -a $LogPath
    exit 1
fi


# Install Homebrew

if [[ -n "$SUDO_USER" && "$SUDO_USER" != "root" ]]; then
    su - $SUDO_USER -c '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
fi

Owner=$(ls -l /usr/local/bin/brew | awk '{print $3}')

su - $Owner -c "brew update"

# Install other dependencies
su - $Owner -c "brew install curl"
su - $Owner -c "brew install jq"


if [ -f "$InstallDir/ConnectionInfo.json" ]; then
    SavedGUID=$(cat "$InstallDir/ConnectionInfo.json" | su - $Owner -c "jq -r '.DeviceID'")
    DeviceSecret=$(cat "$InstallDir/ConnectionInfo.json" | su - $Owner -c "jq -r '.DeviceSecret // empty'")
    if [[ "$SavedGUID" != "null" && -n "$SavedGUID" ]]; then
        GUID="$SavedGUID"
    fi
fi

rm -r -f /Applications/__BRAND_SLUG__
rm -f /Library/LaunchDaemons/__BRAND_UNIX__-agent.plist

mkdir -p $InstallDir
chmod -R 755 $InstallDir

if [ -z "$UpdatePackagePath" ]; then
    echo  "Downloading client..." >> /tmp/__BRAND_SLUG___Install.log
    curl $HostName/Content/__BRAND_SLUG__-MacOS-arm64.zip --output $InstallDir/__BRAND_SLUG__-MacOS-arm64.zip
else
    echo  "Copying install files..." >> /tmp/__BRAND_SLUG___Install.log
    cp "$UpdatePackagePath" $InstallDir/__BRAND_SLUG__-MacOS-arm64.zip
    rm -f "$UpdatePackagePath"
fi

unzip -o $InstallDir/__BRAND_SLUG__-MacOS-arm64.zip -d $InstallDir
rm -f $InstallDir/__BRAND_SLUG__-MacOS-arm64.zip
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

curl --head $HostName/Content/__BRAND_SLUG__-MacOS-arm64.zip | grep -i "etag" | cut -d' ' -f 2 > $InstallDir/etag.txt


plistFile="<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
    <key>Label</key>
    <string>com.__BRAND_UNIX__.agent</string>
    <key>ProgramArguments</key>
    <array>
        <string>$InstallDir/__BRAND_SLUG___Agent</string>
    </array>
    <key>KeepAlive</key>
    <true/>
</dict>
</plist>"
echo "$plistFile" > "/Library/LaunchDaemons/__BRAND_UNIX__-agent.plist"


sudo launchctl bootstrap system /Library/LaunchDaemons/__BRAND_UNIX__-agent.plist
sudo launchctl kickstart -k system/com.__BRAND_UNIX__.agent