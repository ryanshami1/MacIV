# What both installers need. MacIV's i4 page shows the "==>" and "error:" lines.
die() { print -u2 "error: $*"; exit 1; }; say() { print "==> $*"; }
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
[[ -n ${DEVELOPER_DIR:-} || $(xcode-select -p 2>/dev/null) == *.app/* ]] || export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version > /dev/null 2>&1 || die "Xcode is needed. Get it from the App Store, open it once, then try again."
# The device given as DEVICE, or the first iPhone or iPad on a cable.
find_device() {
  local f=$(mktemp); xcrun devicectl list devices --json-output $f > /dev/null 2>&1 || true
  DEVICE=${DEVICE:-} python3 -I - $f "$1" <<'P'
import json, os, sys
try: l = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: l = []
want = os.environ["DEVICE"]; kinds = sys.argv[2].split()
for d in l:
    h = d.get("hardwareProperties", {})
    if h.get("reality") == "physical" and h.get("deviceType") in kinds and (not want or h.get("udid") == want): print(h["udid"]); break
P
  rm -f $f
}
# The Apple account's team: TEAM_ID, the one of the signing certificate, or the one Xcode knows.
find_team() {
  [[ -n ${TEAM_ID:-} ]] && { print $TEAM_ID; return; }
  local t=$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | grep -oE 'OU ?= ?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' | head -1 || true)
  [[ -n $t ]] && { print $t; return; }
  defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -I -c 'import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
print(next((t["teamID"] for l in d.values() for t in l), ""))' 2>/dev/null || true
}
# An app's name belongs to the first account that used it, so every account gets its own, except where the plain one is already in use here.
name_for() {
  local f; for f in ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision(N); do security cms -D -i $f 2>/dev/null | grep -q "<string>$2.$1</string>" && { print $1; return; }; done; print $1.${(L)2}
}
