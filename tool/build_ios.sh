#!/bin/bash
set -euo pipefail

mode="${1:-unsigned}"
if [[ "$mode" != unsigned && "$mode" != archive ]]; then
  printf '%s\n' 'Usage: bash tool/build_ios.sh [unsigned|archive]' >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  printf '%s\n' 'iOS requires macOS and Xcode. Use the prepared GitHub Actions workflow from Windows.' >&2
  exit 2
fi
project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
for command in flutter xcodebuild xcrun pod python3; do
  command -v "$command" >/dev/null || { printf 'Missing tool: %s\n' "$command" >&2; exit 2; }
done
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
flutter --version --machine | python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["frameworkVersion"] == "3.50.0", "Install Flutter 3.50.0 for this locked project"'
flutter config --enable-swift-package-manager
flutter pub get --enforce-lockfile

if [[ "$mode" == unsigned ]]; then
  flutter build ios --release --no-codesign --no-pub
  python3 tool/verify_ios_bundle.py build/ios/iphoneos/Runner.app
  printf '%s\n' 'Unsigned iPhone build verified. This .app is not installable on a real iPhone without Apple signing.'
else
  # Uses the Team/Bundle ID and signing configuration set by the Apple owner in
  # Xcode or the hosted build provider. No guessed Team and no stored secrets.
  # This command builds/exports locally; it does not upload to App Store Connect.
  flutter build ipa --release --no-pub
  printf '%s\n' 'See build/ios/archive and build/ios/ipa. Nothing has been uploaded to Apple.'
fi
