#!/bin/bash
# Construit build/PushUp.ipa, non signé, pour SideStore ou AltStore (ils le signent avec votre Apple ID).
# Sur le Mac, depuis la racine du dépôt : scripts/make-ipa.sh
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build/ipa build/Payload build/PushUp.ipa
xcodebuild -project PushUpApp/PushUp.xcodeproj -scheme PushUp \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/ipa \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  PUSHUP_APP_GROUP=NO build | tail -n 5
mkdir -p build/Payload
cp -R build/ipa/Build/Products/Release-iphoneos/PushUp.app build/Payload/
(cd build && zip -qry PushUp.ipa Payload)
rm -rf build/Payload
echo "OK : $(pwd)/build/PushUp.ipa"
