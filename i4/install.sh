#!/bin/zsh
# install.sh: builds i4 and puts it on the iPhone or iPad that is connected.
# MacIV's i4 page does the same with buttons. DEVICE=, TEAM_ID= and BUNDLE_ID= say otherwise than what is found.
set -euo pipefail
here=${0:A:h}; . $here/common.sh
w=${WORK:-$HOME/Library/Caches/app.maciv.MacIV}
alone
say "Looking for your device"
device=$(find_device "iPhone iPad"); [[ -n $device ]] || die "No iPhone or iPad was found. Connect it with a cable, unlock it and tap Trust."
team=$(find_team); [[ -n $team ]] || die "Sign in to Xcode with your Apple account first: Xcode, Settings, Accounts."
bundle=${BUNDLE_ID:-$(name_for app.maciv.i4 $team $device)}; [[ -n $bundle ]] || exit 1
trap put_back EXIT; trap 'exit 143' TERM INT
fresh $bundle $team
say "Building i4"
# A copy, as Xcode writes into the project it builds.
mkdir -p $w/i4; rsync -a --delete --exclude xcuserdata $here/ $w/i4/i4/; rsync -a --delete $here/../Sources/MacIV/ $w/i4/Sources/MacIV/
log=$w/i4.log
xcodebuild -project $w/i4/i4/i4.xcodeproj -scheme i4 -destination 'generic/platform=iOS' -derivedDataPath $w/i4-build -allowProvisioningUpdates DEVELOPMENT_TEAM=$team PRODUCT_BUNDLE_IDENTIFIER=$bundle build > $log 2>&1 ||
  { grep -E "error:" $log | grep -v '`-' | sort -u | head -3 | sed 's/.*error: //' >&2; die "Xcode couldn't build i4. The whole report is in $log"; }
say "Putting i4 on the device"
app=$w/i4-build/Build/Products/Debug-iphoneos/i4.app; ok=
# Over Wi-Fi the first try is sometimes cut off.
for i in 1 2 3; do xcrun devicectl device install app --device $device $app > $log 2>&1 && { ok=1; break; }; sleep 5; done
[[ -n $ok ]] || { grep -iE "error|reason" $log | head -4 >&2; die "i4 couldn't be installed. Unlock the device, keep it near or on a cable, turn on Developer Mode, and check that no more than three apps from a free account are on it."; }
noted i4 $device $app/embedded.mobileprovision
say "i4 is on the device"
