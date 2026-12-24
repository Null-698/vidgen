#!/bin/bash
set -euo pipefail
app=Payload/Vidgen.app
mkdir -p "$app"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos clang -target arm64-apple-ios17.0 -isysroot "$sdk" -Iengine/include -O2 -c Generate.c -o Generate.o
header=$(find voice -name c-api.h | grep sherpa | head -1)
libs=()
while read -r f; do libs+=("$f"); done < <(find voice -path "*/ios-arm64/*.a")
xcrun --sdk iphoneos clang -target arm64-apple-ios17.0 -isysroot "$sdk" -I"$(dirname "$header")" -O2 -c Voice.c -o Voice.o
cp -R voice/kokoro-en-v0_19 "$app/Kokoro"
cp -R Sounds "$app/"
xcrun --sdk iphoneos swiftc -parse-as-library -swift-version 5 -O -sdk "$sdk" -target arm64-apple-ios17.0 \
  -import-objc-header Generate.h *.swift Voice.o "${libs[@]}" -framework CoreML -framework AudioToolbox Generate.o native/libvid.a \
  -lc++ -lz -framework Metal -framework MetalKit -framework Accelerate -framework Foundation \
  -framework CoreGraphics -framework CoreVideo -framework AVFoundation -framework UIKit -framework AVKit \
  -Xlinker -dead_strip -o "$app/Vidgen"
cp Info.plist "$app/"
cp engine/LICENSE "$app/EngineLicense.txt"
cp engine/ggml/LICENSE "$app/GGMLLicense.txt"
plutil -lint "$app/Info.plist"
if codesign -d "$app/Vidgen" 2>/dev/null; then codesign --remove-signature "$app/Vidgen"; fi
xcrun lipo "$app/Vidgen" -verify_arch arm64
if codesign -d "$app/Vidgen" 2>/dev/null; then echo "Unexpected signature"; exit 1; fi
zip -qr Vidgen.ipa Payload
unzip -t Vidgen.ipa
shasum -a 256 Vidgen.ipa
