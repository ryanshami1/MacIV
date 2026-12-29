# What both installers need. MacIV's i4 page shows the "==>" and "error:" lines.
die() { print -u2 "error: $*"; exit 1; }; say() { print "==> $*"; }
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
[[ -n ${DEVELOPER_DIR:-} || $(xcode-select -p 2>/dev/null) == *.app/* ]] || export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version > /dev/null 2>&1 || die "Xcode is needed. Get it from the App Store, open it once, then try again."
# The devices that can be reached, or only the one given as DEVICE.
all_devices() {
  local f=$(mktemp); xcrun devicectl list devices --json-output $f > /dev/null 2>&1 || true
  DEVICE=${DEVICE:-} python3 -I - $f "${1:-iPhone iPad}" <<'P'
import json, os, sys
try: l = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: l = []
want = os.environ["DEVICE"]; kinds = sys.argv[2].split()
for d in l:
    h = d.get("hardwareProperties", {})
    if h.get("reality") == "physical" and h.get("deviceType") in kinds and d.get("connectionProperties", {}).get("tunnelState") != "unavailable" and (not want or h.get("udid") == want): print(h["udid"])
P
  rm -f $f
}
find_device() { all_devices "$1" | head -1; }
# The Apple account's team: TEAM_ID, the one of the signing certificate, or the one Xcode knows.
find_team() {
  [[ -n ${TEAM_ID:-} ]] && { print $TEAM_ID; return; }
  local t=$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | grep -oE 'OU ?= ?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' | head -1 || true)
  [[ -n $t ]] && { print $t; return; }
  defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -I -c 'import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
print(next((t["teamID"] for l in d.values() for t in l), ""))' 2>/dev/null || true
}
state=~/Library/Application\ Support/MacIV/i4; profiles=~/Library/Developer/Xcode/UserData/Provisioning\ Profiles
# The names of the apps on a device; fails when it can't be asked.
apps_on() {
  local f=$(mktemp) r=0
  { xcrun devicectl device info apps --device $1 --json-output $f > /dev/null 2>&1 && python3 -I -c 'import json, sys
for a in json.load(open(sys.argv[1]))["result"]["apps"]: print(a["bundleIdentifier"])' $f 2>/dev/null; } || r=1
  rm -f $f; return $r
}
# name_for name team device: an app's name belongs to the first account that used it, so every account gets its own, except where the plain one is in use already.
# What is on the device counts first, so that installing again never makes a second app.
name_for() {
  local a l f; l=$(apps_on $3) || die "Your device didn't answer. Unlock it, keep it near, and try again."
  for a in ${(f)l}; do [[ $a == $1 || $a == $1.${(L)2} ]] && { print $a; return; }; done
  for f in $profiles/*.mobileprovision(N); do [[ $(app_of $f) == $2.$1 ]] && { print $1; return; }; done; print $1.${(L)2}
}
app_of() { security cms -D -i $1 2>/dev/null | plutil -extract Entitlements.application-identifier raw -o - - 2>/dev/null || true; }
# When a profile ends, in seconds since 1970; 0 when that can't be read.
end_of() { local t=$(security cms -D -i $1 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true); date -j -u -f %Y-%m-%dT%H:%M:%SZ "$t" +%s 2>/dev/null || print 0; }
# Xcode keeps using its profile until it ends. With the old one out of the way it gets a new one, with all its days.
aside=
fresh() {
  local f; mkdir -p $w; for f in $profiles/*.mobileprovision(N); do [[ $(app_of $f) == $2.$1 ]] && (( $(end_of $f) - $(date +%s) < 6 * 86400 )) && { aside=$f; mv $f $w/old.mobileprovision; }; done; return 0
}
# If there was no new one, the old one goes back.
put_back() {
  local f a; [[ -n $aside && -f $w/old.mobileprovision ]] || return 0; a=$(app_of $w/old.mobileprovision)
  for f in $profiles/*.mobileprovision(N); do [[ $(app_of $f) == $a ]] && { rm -f $w/old.mobileprovision; return 0; }; done; mv $w/old.mobileprovision $aside
}
# noted app device profile: until when it runs, for MacIV's i4 page and renew.sh.
noted() { mkdir -p $state; end_of $3 > $state/$2.$1; }
# (The two traps are set by the scripts themselves, as zsh ends a function's own EXIT trap with the function.)
# Only one installation at a time.
alone() { zmodload zsh/system; mkdir -p $state; : >> $state/lock; zsystem flock -t 0 $state/lock 2>/dev/null || die "Something is being installed already. Try again when it is done."; }
