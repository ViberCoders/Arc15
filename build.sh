#!/bin/bash
# Builds the rootless .deb on Linux or macOS with clang + lld + ldid. SDK=path/to/iPhoneOS15.x.sdk ./build.sh
set -euo pipefail
cd "$(dirname "$0")"
SDK=${SDK:?set SDK to an iPhoneOS SDK path}; LDID=${LDID:-ldid}
VERSION=$(sed -n "s/^Version: //p" layout/DEBIAN/control)   # the only place the version is set
B=build; J=$B/pkg/var/jb; rm -rf $B; mkdir -p $J $B/res
cp -R layout/DEBIAN $B/pkg/
python3 resources.py $B/res $J $VERSION
mkdir -p $J/Library/RemoteCompanion/AddOns; cp addon/arc15.json addon/arc15-purple.png $J/Library/RemoteCompanion/AddOns/
CF="-target arm64-apple-ios15.0 -isysroot $SDK -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -Wno-objc-method-access -fuse-ld=lld -dynamiclib"
clang $CF "-DA15_VERSION=@\"$VERSION\"" tweak/ARC15.m tweak/A15Actions.m -framework Foundation -framework UIKit -framework CoreGraphics \
  -install_name /var/jb/Library/MobileSubstrate/DynamicLibraries/ARC15.dylib \
  -o $J/Library/MobileSubstrate/DynamicLibraries/ARC15.dylib
P=$J/Library/PreferenceBundles/ARC15Prefs.bundle; mkdir -p $P; cp $B/res/* $P/
clang $CF prefs/A15Prefs.m -framework Foundation -framework UIKit -framework CoreGraphics \
  -F $SDK/System/Library/PrivateFrameworks -framework Preferences -framework UniformTypeIdentifiers -framework PhotosUI -framework QuartzCore \
  -install_name /var/jb/Library/PreferenceBundles/ARC15Prefs.bundle/ARC15Prefs -o $P/ARC15Prefs
$LDID -S $J/Library/MobileSubstrate/DynamicLibraries/ARC15.dylib $P/ARC15Prefs
chmod -R u=rwX,go=rX $B/pkg
echo "Installed-Size: $(du -sk $B/pkg/var | cut -f1)" >> $B/pkg/DEBIAN/control
dpkg-deb --root-owner-group -Zgzip -b $B/pkg com.0utlier.arc15_${VERSION}_iphoneos-arm64.deb
