"""Validate a real Xcode-built .app before considering it for signing."""
import argparse
from pathlib import Path
import plistlib
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('app', type=Path)
args = parser.parse_args()
app = args.app.resolve(strict=True)
with (app / 'Info.plist').open('rb') as f:
    info = plistlib.load(f)
assert info['CFBundleDisplayName'] == 'NexoBluth'
assert int(info['MinimumOSVersion'].split('.')[0]) >= 15
for key in ['NSBluetoothAlwaysUsageDescription', 'NSCameraUsageDescription', 'NSMicrophoneUsageDescription']:
    assert info.get(key), key
assert 'audio' not in info.get('UIBackgroundModes', [])
assert not info.get('NSAppTransportSecurity', {}).get('NSAllowsArbitraryLoads', False)
opus = app / 'Frameworks/opus.framework/opus'
assert opus.is_file(), 'Bundled Opus framework missing'
symbols = subprocess.check_output(['xcrun', 'nm', '-gU', str(opus)], text=True)
for symbol in ['_opus_get_version_string', '_opus_encoder_create', '_opus_decoder_create', '_opus_encode', '_opus_decode']:
    assert any(line.endswith(' ' + symbol) for line in symbols.splitlines()), symbol
# DynamicLibrary.process() needs opus loaded, not merely present in the bundle.
binaries = [app / info['CFBundleExecutable']]
for framework in app.glob('Frameworks/*.framework'):
    with (framework / 'Info.plist').open('rb') as f:
        metadata = plistlib.load(f)
    binaries.append(framework / metadata['CFBundleExecutable'])
linked = '\n'.join(subprocess.check_output(['xcrun', 'otool', '-L', str(binary)], text=True)
                   for binary in binaries if binary != opus)
assert 'opus.framework/opus' in linked, 'Opus has no load dependency'
print(f"iOS {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), minimum {info['MinimumOSVersion']}")
print('Permissions, linked Opus symbols and bundle structure: OK. Signing and real BLE remain separate checks.')
