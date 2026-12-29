#!/bin/zsh
# renew.sh: with a free Apple account an app runs for 7 days. This gives i4, and Liberty Pro Max if it is there,
# new days before they are over, on every device that answers over Wi-Fi or a cable. An app that was taken off the
# device stays off. MacIV's i4 page can have it run every three hours; DAYS= says how early it renews.
set -uo pipefail
here=${0:A:h}; . $here/common.sh
now=$(date +%s); days=${DAYS:-3}; mkdir -p $state
left() { print $(( ($(cat $state/$1.$2 2>/dev/null || print $now) - now) / 3600 )); }
for device in ${(f)"$(all_devices)"}; do
  apps=$(apps_on $device) || { say "$device doesn't answer"; continue; }
  open=$(xcrun devicectl device info processes --device $device 2>/dev/null || true)
  for a in i4 liberty-pro-max; do
    [[ $'\n'$apps == *$'\n'app.maciv.${a//-/}* ]] || { rm -f $state/$device.$a; continue; }
    h=$(left $device $a); (( h >= days * 24 )) && { say "$a: $h hours left"; continue; }
    # Installing closes the app, so while it is open that waits, unless little time is left.
    case $a in i4) p=/i4.app/;; *) p=/LibertyProMax.app/;; esac
    [[ $open == *$p* ]] && { (( h >= 24 )) || [[ ! -f $state/$device.$a ]]; } && { say "$a is open, later"; continue; }
    if [[ $a == i4 ]]; then DEVICE=$device zsh $here/install.sh
    else
      game=$(defaults read app.maciv.MacIV gameFolder 2>/dev/null || true); [[ -d ~/Library/Caches/app.maciv.MacIV/liberty-pro-max/out/apple/out ]] || { say "$a has to be installed again from MacIV"; continue; }
      RENEW=1 DEVICE=$device zsh $here/liberty-pro-max/install.sh "$game"
    fi && say "$a is renewed" || say "$a couldn't be renewed, trying again later"
  done
done
# Says so once a day when an app is about to stop and the device wasn't there.
for f in $state/*.(i4|liberty-pro-max)(N); do
  h=$(( ($(< $f) - now) / 3600 )); (( h < 24 && h > -48 )) || continue; [[ -n $(find $state/told -mmin -1200 2>/dev/null) ]] && break; touch $state/told
  osascript -e 'display notification "Unlock your iPhone or iPad on the same Wi-Fi as this Mac, or connect it with a cable." with title "i4 is about to stop opening"' > /dev/null 2>&1 || true; break
done
exit 0
