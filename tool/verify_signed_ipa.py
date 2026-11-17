"""Verify the exported App Store IPA, its signing identity and vault entitlements."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile

from ios_profile import BUNDLE_ID, CERTIFICATE_SHA1, TEAM_ID, validate_profile


def output(*args):
    return subprocess.check_output(args)


ipas = list(Path('build/ios/ipa').glob('*.ipa'))
if len(ipas) != 1:
    raise RuntimeError('Exactly one exported IPA is required; archive-only is not success')
ipa = ipas[0]
with tempfile.TemporaryDirectory(prefix='nexobluth-ipa-', dir=os.environ['RUNNER_TEMP']) as temporary:
    root = Path(temporary)
    subprocess.run(['ditto', '-x', '-k', str(ipa), str(root)], check=True)
    applications = list((root / 'Payload').glob('*.app'))
    if len(applications) != 1:
        raise RuntimeError('IPA must contain one application')
    app = applications[0]
    subprocess.run(['codesign', '--verify', '--deep', '--strict', '--verbose=2', str(app)], check=True)
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    assert info['CFBundleIdentifier'] == BUNDLE_ID
    assert info['CFBundleVersion'] == str(int(os.environ['GITHUB_RUN_NUMBER']) + 4)
    profile = validate_profile(plistlib.loads(output('security', 'cms', '-D', '-i', str(app / 'embedded.mobileprovision'))))
    entitlements = plistlib.loads(output('codesign', '-d', '--entitlements', ':-', str(app)))
    assert entitlements['application-identifier'] == f'{TEAM_ID}.{BUNDLE_ID}'
    assert entitlements['com.apple.developer.team-identifier'] == TEAM_ID
    assert entitlements.get('get-task-allow', False) is False
    assert entitlements.get('beta-reports-active') is True
    assert entitlements['keychain-access-groups'] == [f'{TEAM_ID}.{BUNDLE_ID}']
    prefix = root / 'signer-'
    output('codesign', '-d', '--extract-certificates', str(prefix), str(app))
    assert hashlib.sha1(Path(str(prefix) + '0').read_bytes()).hexdigest().upper() == CERTIFICATE_SHA1
    subprocess.run(['python3', 'tool/verify_ios_bundle.py', str(app)], check=True)
    report = {
        'bundleId': BUNDLE_ID, 'teamId': TEAM_ID,
        'version': info['CFBundleShortVersionString'], 'buildNumber': info['CFBundleVersion'],
        'profileName': profile['Name'], 'profileUuid': profile['UUID'],
        'profileExpiresUtc': profile['ExpirationDate'].isoformat() + 'Z',
        'certificateSha1': CERTIFICATE_SHA1, 'commit': os.environ['GITHUB_SHA'],
        'ipaSha256': hashlib.sha256(ipa.read_bytes()).hexdigest(),
        'codeSignatureVerified': True, 'opusVerified': True, 'uploadedToApple': False,
    }
    artifacts = Path('artifacts')
    artifacts.mkdir(exist_ok=True)
    (artifacts / 'iOS-signed-validation.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))
