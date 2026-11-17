"""Import signing secrets into an ephemeral GitHub-hosted macOS keychain."""
import argparse
import base64
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import shutil
import subprocess
import sys
import urllib.request

from ios_profile import BUNDLE_ID, CERTIFICATE_SHA1, TEAM_ID, validate_profile

_sensitive_values = [value for name, value in os.environ.items() if name.startswith('NEXO_IOS_') and value]


def run(*args, **kwargs):
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs)
    if result.returncode:
        # Never include full argv: import/unlock commands contain secret passwords.
        detail = result.stderr.decode('utf-8', errors='replace')
        for value in _sensitive_values:
            detail = detail.replace(value, '[REDACTED]')
        operation = args[1] if len(args) > 1 else ''
        if args[0] == 'security' and operation == 'import':
            operation += ' ' + Path(args[2]).name
        raise RuntimeError(f'{Path(args[0]).name} {operation} failed with exit code {result.returncode}: {detail[-1500:].strip()}')
    return result.stdout


def signing_directory():
    if sys.platform != 'darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        raise RuntimeError('This helper is only for a disposable GitHub-hosted macOS runner')
    return Path(os.environ['RUNNER_TEMP']).resolve() / 'nexobluth-signing'


def setup():
    directory = signing_directory()
    directory.mkdir(mode=0o700)
    keychain = directory / 'nexobluth.keychain-db'
    original_keychains = shlex.split(run('security', 'list-keychains', '-d', 'user').decode())
    state = {'keychain': str(keychain), 'originalKeychains': original_keychains, 'profiles': []}
    state_file = directory / 'cleanup.json'
    state_file.write_text(json.dumps(state))
    for name, filename in [('NEXO_IOS_CERTIFICATE_BASE64', 'distribution.p12'), ('NEXO_IOS_PROFILE_BASE64', 'profile.mobileprovision')]:
        raw = base64.b64decode(os.environ[name], validate=True)
        path = directory / filename
        path.write_bytes(raw)
        path.chmod(0o600)
    profile_data = run('security', 'cms', '-D', '-i', str(directory / 'profile.mobileprovision'))
    profile = validate_profile(plistlib.loads(profile_data))
    # Verify the CMS signature cryptographically; Xcode validates eligibility at export.
    run('openssl', 'cms', '-verify', '-inform', 'DER', '-in', str(directory / 'profile.mobileprovision'), '-noverify', '-out', os.devnull)
    keychain_password = secrets.token_urlsafe(48)
    _sensitive_values.append(keychain_password)
    print(f'::add-mask::{keychain_password}', flush=True)
    run('security', 'create-keychain', '-p', keychain_password, str(keychain))
    run('security', 'set-keychain-settings', '-lut', '3600', str(keychain))
    run('security', 'unlock-keychain', '-p', keychain_password, str(keychain))
    run('security', 'list-keychains', '-d', 'user', '-s', str(keychain), *original_keychains)
    try:
        run('security', 'import', str(directory / 'distribution.p12'), '-P', os.environ['NEXO_IOS_CERTIFICATE_PASSWORD'],
            '-k', str(keychain), '-t', 'cert', '-f', 'pkcs12', '-T', '/usr/bin/codesign', '-T', '/usr/bin/security')
    except RuntimeError as error:
        if 'already exists in the keychain' not in str(error):
            raise
        # Some importers report a duplicate after installing the identity. Never
        # accept this unless the expected certificate AND private key are present.
        existing = run('security', 'find-identity', '-v', '-p', 'codesigning', str(keychain)).decode()
        if CERTIFICATE_SHA1 not in existing:
            raise
        print('P12 import reported a duplicate; exact valid identity verified in the temporary keychain.')
    # Apple's public intermediate, needed to construct the code signing chain.
    intermediate = directory / 'AppleWWDRCAG3.cer'
    with urllib.request.urlopen('https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer', timeout=30) as response:
        intermediate.write_bytes(response.read())
    subject = run('openssl', 'x509', '-inform', 'DER', '-in', str(intermediate), '-noout', '-subject').decode()
    if 'Apple Worldwide Developer Relations Certification Authority' not in subject or 'G3' not in subject:
        raise ValueError('Unexpected Apple intermediate certificate')
    try:
        run('security', 'import', str(intermediate), '-k', str(keychain))
    except RuntimeError as error:
        if 'already exists in the keychain' not in str(error):
            raise
        existing = run('security', 'find-certificate', '-a', '-p').decode()
        certificates = [base64.b64decode(pem) for pem in re.findall(
            r'-----BEGIN CERTIFICATE-----\s*(.*?)\s*-----END CERTIFICATE-----', existing, re.DOTALL)]
        if intermediate.read_bytes() not in certificates:
            raise ValueError('Duplicate intermediate does not match the official Apple G3 certificate') from None
        print('Official Apple G3 intermediate already installed; exact DER certificate verified.')
    run('security', 'set-key-partition-list', '-S', 'apple-tool:,apple:', '-k', keychain_password, str(keychain))
    identities = run('security', 'find-identity', '-v', '-p', 'codesigning', str(keychain)).decode()
    if CERTIFICATE_SHA1 not in identities:
        raise ValueError('Expected valid Apple Distribution identity is missing')
    for folder in ['Library/MobileDevice/Provisioning Profiles', 'Library/Developer/Xcode/UserData/Provisioning Profiles']:
        destination = Path.home() / folder / (profile['UUID'] + '.mobileprovision')
        destination.parent.mkdir(parents=True, exist_ok=True)
        if destination.exists():
            raise FileExistsError('Refusing to overwrite an existing provisioning profile')
        state['profiles'].append(str(destination))
        state_file.write_text(json.dumps(state))
        shutil.copyfile(directory / 'profile.mobileprovision', destination)
    export = {
        'method': 'app-store-connect', 'destination': 'export',
        'teamID': TEAM_ID, 'signingStyle': 'manual', 'signingCertificate': CERTIFICATE_SHA1,
        'provisioningProfiles': {BUNDLE_ID: profile['UUID']}, 'manageAppVersionAndBuildNumber': False,
    }
    (directory / 'ExportOptions.plist').write_bytes(plistlib.dumps(export))
    run('python3', 'tool/configure_ios_signing.py', profile['UUID'])
    run('plutil', '-lint', 'ios/Runner.xcodeproj/project.pbxproj')
    (directory / 'distribution.p12').unlink()
    print(f'Apple Distribution identity verified. Profile: {profile["Name"]} ({profile["UUID"]}).')


def cleanup():
    directory = signing_directory()
    state_file = directory / 'cleanup.json'
    failures = []
    if state_file.exists():
        state = json.loads(state_file.read_text())
        try:
            run('security', 'list-keychains', '-d', 'user', '-s', *state['originalKeychains'])
        except RuntimeError as error:
            failures.append(str(error))
        keychain = Path(state['keychain'])
        if keychain.exists():
            try:
                run('security', 'delete-keychain', str(keychain))
            except RuntimeError as error:
                failures.append(str(error))
        for entry in state['profiles']:
            Path(entry).unlink(missing_ok=True)
    if directory.exists():
        shutil.rmtree(directory)
    if failures:
        raise RuntimeError('; '.join(failures))
    print('Temporary signing files, profiles and keychain removed.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['setup', 'cleanup'])
    action = parser.parse_args().action
    try:
        setup() if action == 'setup' else cleanup()
    except Exception as error:
        print(f'Signing {action} failed: {error}', file=sys.stderr)
        sys.exit(1)
