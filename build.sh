#!/bin/sh
set -e
rm -rf Payload LocalPod.ipa
mkdir -p Payload/LocalPod.app
xcrun --sdk iphoneos swiftc -target arm64-apple-ios16.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -O -parse-as-library -module-name LocalPod Sources/*.swift -o Payload/LocalPod.app/LocalPod
cp Info.plist Payload/LocalPod.app/
codesign -s - Payload/LocalPod.app
zip -qr LocalPod.ipa Payload
