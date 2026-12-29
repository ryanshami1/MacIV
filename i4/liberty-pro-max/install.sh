#!/bin/zsh
# install.sh "/path/to/Grand Theft Auto IV" [folder for the build]
# Optional: puts Liberty Pro Max, and with it the playable game, on an iPhone
# next to i4. i4 doesn't need it.
#
# It gets Liberty Pro Max's own source, translates the code of your GTAIV.exe
# with the Liberty Pro Max Builder you have on this Mac, builds the iPhone app,
# signs it with your Apple account (a free one works on an iPhone 17e) and
# copies your game to the phone, about 22 GB with both episodes. Your game
# folder and the Liberty Pro Max on this Mac are only read.
#
# Needs: Xcode with your Apple account signed in, the iPhone on a cable,
# unlocked and in Developer Mode, 22 GB free on the Mac, and
#   brew install cmake ninja pkgconf nasm llvm
# Run it again to go on after a break, or when the app stops opening after 7
# days with a free account; what is there already is kept.
set -euo pipefail
here=${0:A:h}; . $here/../common.sh; alone
[[ $# -ge 1 && -f $1/GTAIV.exe ]] || die 'Give the folder with GTAIV.exe: ./install.sh "/path/to/Grand Theft Auto IV"'
game=${1:A}; w=${2:-$HOME/Library/Caches/app.maciv.MacIV/liberty-pro-max}; w=${w:A}; [[ $w == *" "* ]] && die "the build folder's path can't have spaces: $w"
pin=9bc800e
[[ $(shasum -a 256 $game/GTAIV.exe | cut -d' ' -f1) == 3d90e7c516fa450ca002e5031e62c0f66b404590f33e6cc9793b0da4fffbfd0f ]] || die "this isn't GTAIV.exe 1.0.8.0"
for t in cmake ninja nasm pkg-config; do command -v $t > /dev/null || die "$t is missing: brew install cmake ninja pkgconf nasm llvm"; done
llvm=/opt/homebrew/opt/llvm; [[ -d $llvm/include/llvm/Demangle ]] || die "llvm is missing: brew install llvm"
kit=; for a in ${BUILDER:-} "/Applications/Liberty Pro Max Builder.app" "$HOME/Downloads/Liberty Pro Max Builder.app"; do [[ -x $a/Contents/Resources/kit/bin/recomp_lift ]] && { kit=$a/Contents/Resources/kit; break; }; done
[[ -n $kit ]] || die "the Liberty Pro Max Builder app wasn't found; give its place as BUILDER=/path/to/it.app"
device=$(find_device iPhone); [[ -n $device ]] || die "No iPhone was found. Connect it with a cable, unlock it and tap Trust."
team=$(find_team); [[ -n $team ]] || die "Sign in to Xcode with your Apple account first: Xcode, Settings, Accounts."
bundle=${BUNDLE_ID:-$(name_for app.maciv.libertypromax $team $device)}; [[ -n $bundle ]] || exit 1
(( $(df -g $HOME | awk 'NR == 2 {print $4}') >= 22 )) || die "About 22 GB have to be free on this Mac while the game is copied."

say "Getting Liberty Pro Max"
# Each lands under its own name only when it is complete, so that a break does no harm.
if [[ ! -d $w ]]; then rm -rf $w.new; mkdir -p ${w:h}; git clone -q https://github.com/Awis13/liberty-pro-max $w.new; git -C $w.new checkout -q $pin; git -C $w.new apply $here/iphone.patch; mv $w.new $w; fi
cd $w; if [[ ! -d vendor/x86recomp ]]; then rm -rf vendor/new; mkdir -p vendor; git clone -q --branch liberty https://github.com/Awis13/x86recomp vendor/new; git -C vendor/new checkout -q "$(cut -d' ' -f2 X86RECOMP)"; git -C vendor/new apply $here/threads.patch; mv vendor/new vendor/x86recomp; fi
cmp -s $kit/manifest/gtaiv.manifest manifest/gtaiv.manifest || die "your Builder is of another version than this source ($pin)"

say "Building its libraries"
[[ -f out/apple/.deps ]] || { PLATFORMS=ios tools/apple_deps.sh; touch out/apple/.deps; }

say "Translating your game's code"
[[ -f generated/.done ]] || { OBJDUMP=$(xcrun -f llvm-objdump) GTAIV_GAME_DIR=$game LIFTER=$kit/bin/recomp_lift tools/lift.sh; touch generated/.done; }

say "Building Liberty Pro Max"
# CORE-MATH is only for 64-bit games, which GTA IV isn't, so the system's own functions stand in for it.
python3 -I - $w/out/coremath <<'P'
import os, sys
for f in "32/acosf 32/asinf 32/atanf 32/atan2f 32/cosf 32/logf 32/log2f 32/log10f 32/powf 32/sinf 32/tanf 64/atan 64/cos 64/exp 64/log 64/pow 64/sin".split():
    b, n = f.split("/"); t = "float" if b == "32" else "double"; two = n in ("atan2f", "powf", "pow"); d = n[:-1] if b == "32" else n
    p = "%s/src/binary%s/%s/%s.c" % (sys.argv[1], b, d, n); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write("#include <math.h>\n%s cr_%s(%s a%s) { return %s(a%s); }\n" % (t, n, t, ", %s b" % t if two else "", n, ", b" if two else ""))
P
cmake --preset iphoneos -DRECOMP_LLVM_ROOT=$llvm -DFETCHCONTENT_SOURCE_DIR_COREMATH=$w/out/coremath > /dev/null
cmake --build --preset iphoneos

say "Signing and installing it"
trap put_back EXIT; trap 'exit 143' TERM INT
fresh $bundle $team
# Xcode makes the profile for a tiny empty app with the same name, as only Xcode can for a free account.
stub=$w/out/stub; mkdir -p $stub/App $stub/Stub.xcodeproj out/apple/profiles out/icons
print 'import SwiftUI\n@main struct Stub: App { var body: some Scene { WindowGroup { Text("Liberty Pro Max") } } }' > $stub/App/Stub.swift
python3 -I - $here/../i4.xcodeproj/project.pbxproj $stub/Stub.xcodeproj/project.pbxproj $bundle <<'P'
import re, sys
t = open(sys.argv[1]).read()
for n in ("7 /\\* MacIV \\*/", "9 [^\n]*"): t = re.sub(r"\n[^\n]*14000000000000000000000" + n + r" = [^\n]*", "", t)
t = t.replace("140000000000000000000007, ", "").replace(", 140000000000000000000007", "").replace("app.maciv.i4", sys.argv[3]).replace("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ", "").replace("i4", "Stub")
open(sys.argv[2], "w").write(re.sub(r'INFOPLIST_FILE = "?Info.plist"?; ', "", t))
P
(cd $stub && xcodebuild -project Stub.xcodeproj -target Stub -configuration Debug -sdk iphoneos -allowProvisioningUpdates DEVELOPMENT_TEAM=$team SYMROOT=$stub/out build -quiet)
cp $stub/out/Debug-iphoneos/Stub.app/embedded.mobileprovision out/apple/profiles/libertypromax.mobileprovision
icon="/Applications/Liberty Pro Max.app/Contents/Resources/AppIcon.icns"; [[ -f $icon ]] && sips -s format png -Z 1024 $icon --out out/icons/icon1024.png > /dev/null
tools/ios_bundle.sh $device || { sleep 5; tools/ios_bundle.sh $device; }
noted liberty-pro-max $device out/apple/profiles/libertypromax.mobileprovision
[[ -z ${RENEW:-} ]] || { say "Liberty Pro Max is renewed"; exit 0; }

# The files stay on the phone when the app is installed again.
rm -f $w/out/status; xcrun devicectl device copy from --device $device --domain-type appDataContainer --domain-identifier $bundle --source Documents/game/.gtaiv-transfer-status --destination $w/out/status > /dev/null 2>&1 || true
if [[ -f $w/out/status && $(< $w/out/status) == ready ]]; then say "Your game is on the iPhone already"; else
  say "Copying your game to the iPhone"
  STATE=$w/out/sent-$device.state PARALLEL=3 python3 tools/ios_push_game.py $game $device $bundle
fi
say "Liberty Pro Max is on the iPhone"
