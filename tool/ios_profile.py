"""Validate a decoded App Store provisioning profile without logging its contents."""
import datetime
import hashlib
import re

TEAM_ID = '7G674CY6CW'
BUNDLE_ID = 'com.nexobluth.nexobluth'
CERTIFICATE_SHA1 = '1D403569E907EA28A095A3565498E4D9FC3BEBCF'


def validate_profile(profile):
    if profile.get('TeamIdentifier') != [TEAM_ID]:
        raise ValueError('Unexpected Apple team')
    if profile.get('ApplicationIdentifierPrefix') != [TEAM_ID]:
        raise ValueError('Unexpected App ID prefix')
    entitlements = profile['Entitlements']
    if entitlements.get('application-identifier') != f'{TEAM_ID}.{BUNDLE_ID}':
        raise ValueError('Profile is not for NexoBluth')
    if entitlements.get('com.apple.developer.team-identifier') != TEAM_ID:
        raise ValueError('Unexpected team entitlement')
    if entitlements.get('get-task-allow') is not False:
        raise ValueError('Development profile is not allowed')
    if profile.get('ProvisionedDevices') or profile.get('ProvisionsAllDevices'):
        raise ValueError('Ad Hoc / enterprise profiles are not allowed')
    if entitlements.get('beta-reports-active') is not True:
        raise ValueError('TestFlight entitlement is missing')
    if 'iOS' not in profile.get('Platform', []):
        raise ValueError('iOS profile is required')
    expiration = profile['ExpirationDate'].replace(tzinfo=datetime.timezone.utc)
    if expiration <= datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1):
        raise ValueError('Profile is expired or about to expire')
    certificates = profile.get('DeveloperCertificates', [])
    if len(certificates) != 1 or hashlib.sha1(certificates[0]).hexdigest().upper() != CERTIFICATE_SHA1:
        raise ValueError('Profile does not use the verified NexoBluth distribution certificate')
    if not re.fullmatch(r'[0-9a-fA-F-]{36}', profile.get('UUID', '')):
        raise ValueError('Invalid provisioning profile UUID')
    permitted_groups = entitlements.get('keychain-access-groups', [])
    if f'{TEAM_ID}.*' not in permitted_groups and f'{TEAM_ID}.{BUNDLE_ID}' not in permitted_groups:
        raise ValueError('Profile does not allow the existing NexoBluth Keychain group')
    return profile
