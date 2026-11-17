"""Package sources, without machine paths, SDKs, caches or signing keys."""
from pathlib import Path
import argparse
import hashlib
import os
import zipfile

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument('--name', default='NexoBluth-v2.2-source.zip')
args = parser.parse_args()
if Path(args.name).name != args.name or not args.name.endswith('.zip'):
    parser.error('--name must be a ZIP filename, without a directory')
output = root / 'artifacts' / args.name
output.parent.mkdir(exist_ok=True)
excluded_dirs = {
    '.git', '.tooling', '.dart_tool', '.idea', 'artifacts', 'output', 'tmp', 'build', '.gradle',
    '.kotlin', '.cxx', '.symlinks', 'ephemeral', 'Pods', '__pycache__', '.swiftpm', 'xcuserdata',
}
excluded_files = {
    '.flutter-plugins-dependencies', 'local.properties', 'Generated.xcconfig',
    'flutter_export_environment.sh', 'GeneratedPluginRegistrant.java',
    'GeneratedPluginRegistrant.h', 'GeneratedPluginRegistrant.m',
    'key.properties', '.last_build_id',
}
with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED) as z:
    for directory, dirs, files in os.walk(root):
        dirs[:] = sorted(d for d in dirs if d not in excluded_dirs)
        for name in sorted(files):
            path = Path(directory) / name
            if name in excluded_files or path.suffix in {'.iml', '.log', '.jks', '.keystore', '.p8', '.p12', '.mobileprovision', '.cer', '.key', '.pem', '.dpapi', '.pfx', '.certSigningRequest'}:
                continue
            z.write(path, 'NexoBluth/' + path.relative_to(root).as_posix())
with zipfile.ZipFile(output) as z:
    assert z.testzip() is None
    names = set(z.namelist())
    for required in ['pubspec.lock', 'lib/main.dart', 'lib/mesh/router.dart',
                     'android/gradle/wrapper/gradle-wrapper.jar',
                     'ios/Runner/Runner.entitlements', 'docs/MESHTASTIC.md',
                     'lib/voice/live_controller.dart', 'lib/voice/voice_note.dart',
                     'test/voice_test.dart', 'docs/VOIX.md']:
        assert 'NexoBluth/' + required in names, required
    print(f'{len(names)} fichiers, {output.stat().st_size} octets')
with output.open('rb') as f:
    digest = hashlib.file_digest(f, 'sha256').hexdigest()
output.with_suffix('.zip.sha256').write_text(f'{digest}  {output.name}\n', encoding='ascii')
print(output)
print('SHA-256 : ' + digest)
