#!/usr/bin/env bash
# Device-only unsigned IPA. Uses the same locked Rust build and stack gate as CI.
set -euo pipefail
cd "$(dirname "$0")/../../.."
for tool in cargo rustup xcodegen xcodebuild xcrun python3 zip; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done
sdk_version=$(xcrun --sdk iphoneos --show-sdk-version)
if [ "${sdk_version%%.*}" != 26 ]; then
  echo "Select Xcode 26 with xcode-select. This app has a known lifecycle problem with SDK 27." >&2
  exit 1
fi
export IPHONEOS_DEPLOYMENT_TARGET=16.0
xcrun --sdk iphoneos clang -fsyntax-only -fobjc-arc -fblocks \
  -target arm64-apple-ios16.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -Wall -Wextra -Wno-unused-parameter platform/ios/App/DesktopInputBridge.m
rustup target add aarch64-apple-ios
(cd horizon && cargo build --locked --release --target aarch64-apple-ios -p horizon-ios-bridge)
mkdir -p platform/ios/build/rust/device
cp horizon/target/aarch64-apple-ios/release/libhorizon_ios_bridge.a platform/ios/build/rust/device/
(cd platform/ios && xcodegen generate)
xcodebuild -project platform/ios/Horizon.xcodeproj -scheme Horizon -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath platform/ios/build/desktop-input \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app_path=platform/ios/build/desktop-input/Build/Products/Release-iphoneos/Horizon.app
python3 -m venv platform/ios/build/desktop-input-stackcheck
platform/ios/build/desktop-input-stackcheck/bin/pip install --quiet lief capstone
platform/ios/build/desktop-input-stackcheck/bin/python tools/check_stack_budget.py "$app_path/Horizon" 760
# Keep the packaging temporary and scoped to this build; never reuse a stale Payload.
package_dir=$(mktemp -d "${TMPDIR:-/tmp}/imc-desktop-input.XXXXXX")
trap 'rm -rf "$package_dir"' EXIT
mkdir "$package_dir/Payload"
cp -R "$app_path" "$package_dir/Payload/"
(cd "$package_dir" && zip -qry Horizon-keyboard-mouse-unsigned.ipa Payload)
cp "$package_dir/Horizon-keyboard-mouse-unsigned.ipa" platform/ios/
echo "Unsigned IPA: platform/ios/Horizon-keyboard-mouse-unsigned.ipa"
