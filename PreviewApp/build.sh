#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
dest="$PWD/WCLabPreview.ipa"
app="$out/Payload/WCLabPreview.app"
mkdir -p "$app"
xcodebuild -version
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target arm64-apple-ios16.0 -O -module-name WCLabPreview PreviewApp/Preview.swift -o "$app/WCLabPreview"
cp WCLab/WCLabFeatures.json "$app/WCLabFeatures.json"
cp PreviewApp/LICENSE "$app/LICENSE.txt"
python3 - "$app" <<'PY'
import pathlib,plistlib,json,sys,struct,zlib
p=pathlib.Path(sys.argv[1])
d=json.loads((p/'WCLabFeatures.json').read_bytes())
assert len(d['features'])==466 and len(d['categories'])==28
keys=[v['key'] for f in d['features'] for v in f['keys']]
assert len(keys)==len(set(keys))==473
info=dict(CFBundleIdentifier="com.holyean.wclabpreview",CFBundleVersion="1",CFBundleShortVersionString="1.0",CFBundleDisplayName="WCLab 预览",CFBundleName="WCLabPreview",CFBundleExecutable="WCLabPreview",CFBundlePackageType="APPL",CFBundleDevelopmentRegion="zh_CN",CFBundleInfoDictionaryVersion="6.0",LSRequiresIPhoneOS=True,MinimumOSVersion="16.0",UIDeviceFamily=[1],CFBundleSupportedPlatforms=["iPhoneOS"],UILaunchScreen={},UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait"],UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes":False},CFBundleIcons={"CFBundlePrimaryIcon":{"CFBundleIconFiles":["AppIcon60x60"]}})
(p/'Info.plist').write_bytes(plistlib.dumps(info))
def chunk(t,b):
 return struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
def pixel(x,y):
 for n in (35,65):
  a=abs(x-n)
  if (a<12 and 23<=y<28) or (a<9 and 28<=y<69) or ((x-n)**2+(y-69)**2<81):
   if a<5 and 28<=y<(44 if n==35 else 54):break
   return bytes([20,222,137])
 return bytes([23,26,30])
for scale in (2,3):
 n=60*scale
 data=b''.join(b'\x00'+b''.join(pixel(100*x/n,100*y/n) for x in range(n)) for y in range(n))
 png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',n,n,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b'')
 (p/f'AppIcon60x60@{scale}x.png').write_bytes(png)
PY
plutil -lint "$app/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose "$app"
file "$app/WCLabPreview"
(cd "$out" && /usr/bin/zip -qry "$out/WCLabPreview.ipa" Payload)
cp "$out/WCLabPreview.ipa" "$dest"
/usr/bin/unzip -t "$dest"
/usr/bin/shasum -a 256 "$dest"
