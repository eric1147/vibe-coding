#!/bin/bash
# 펫담 앱을 만들어 App Store Connect에 올린다.  사용: ./ship.sh test|main [upload]
#   test = 펫담 테스트(pet-test.html, 시험용 서버)   main = 본 펫담. upload를 빼면 만들기만 하고 올리지 않는다.
set -euo pipefail
cd "$(dirname "$0")"
ID=io.github.eric1147.lattewalk; TEAM=Y4A39J83V5; SET=()
case "${1:-}" in
  main) ;;
  test) ID=$ID.test; SET=(PETDAM_PAGE=pet-test.html "INFOPLIST_KEY_CFBundleDisplayName=펫담 테스트" ASSETCATALOG_COMPILER_APPICON_NAME=AppIconTest);;
  *) sed -n 2,3p "$0"; exit 2;;
esac
OUT=$(mktemp -d); A=$OUT/app.xcarchive
xcodebuild -project LatteWalk.xcodeproj -scheme LatteWalk -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/petdam-dd-$1" -archivePath "$A" CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER=$ID ${SET[@]+"${SET[@]}"} archive > "$OUT/archive.log" 2>&1 \
  || { grep error: "$OUT/archive.log" | head; exit 1; }
# 서명 없이 만든 앱에는 알림 권한이 없으므로 넣어 준다
E=$OUT/ent.plist; plutil -create xml1 "$E"
plutil -insert 'aps-environment' -string production "$E"; plutil -insert 'application-identifier' -string $TEAM.$ID "$E"; plutil -insert 'com\.apple\.developer\.team-identifier' -string $TEAM "$E"
codesign -f -s - --entitlements "$E" "$A/Products/Applications/LatteWalk.app" 2>/dev/null
X=$OUT/export.plist; plutil -create xml1 "$X"
for kv in method=app-store-connect signingStyle=automatic teamID=$TEAM destination=$([ "${2:-}" = upload ] && echo upload || echo export); do plutil -insert "${kv%%=*}" -string "${kv#*=}" "$X"; done
xcodebuild -exportArchive -archivePath "$A" -exportPath "$OUT/out" -exportOptionsPlist "$X" -allowProvisioningUpdates > "$OUT/export.log" 2>&1 \
  || { grep -E 'error' "$OUT/export.log" | head -5; echo "기록: $OUT"; exit 1; }
echo "완료($1 ${2:-만들기만}): $OUT"
