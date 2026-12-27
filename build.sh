#!/bin/zsh
# Builds MacIV.app in ./build. Needs only Xcode or the command line tools.
set -e
cd "${0:A:h}"
swift build -c release
APP=build/MacIV.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources build/AppIcon.iconset
rm -f $APP/Contents/MacOS/MacIV   # a fresh file, so a running copy is not disturbed
cp .build/release/MacIV $APP/Contents/MacOS/MacIV
strip -S -x $APP/Contents/MacOS/MacIV 2>/dev/null   # leaves out this Mac's folder names
cp Resources/Info.plist $APP/Contents/Info.plist
# i4's source and installers, so that MacIV can put i4 on an iPhone by itself.
mkdir -p $APP/Contents/Resources/source/Sources
rsync -a --delete --exclude xcuserdata --exclude .DS_Store i4 $APP/Contents/Resources/source/
rsync -a --delete --exclude .DS_Store Sources/MacIV $APP/Contents/Resources/source/Sources/
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/logo.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/logo.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o $APP/Contents/Resources/AppIcon.icns
codesign --force --sign - $APP
echo "built $PWD/$APP"
