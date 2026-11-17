"""Reject mismatched or development profiles before a signing key is imported."""
import copy
import datetime
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
import ios_profile


class ProfileValidationTest(unittest.TestCase):
    def setUp(self):
        self.profile = {
            'TeamIdentifier': [ios_profile.TEAM_ID],
            'ApplicationIdentifierPrefix': [ios_profile.TEAM_ID],
            'UUID': '4955bb8c-5d3f-46da-80fc-e84053d5b149',
            'Platform': ['iOS'],
            'ExpirationDate': datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=7),
            'DeveloperCertificates': [b'fixture-certificate'],
            'Entitlements': {
                'application-identifier': f'{ios_profile.TEAM_ID}.{ios_profile.BUNDLE_ID}',
                'com.apple.developer.team-identifier': ios_profile.TEAM_ID,
                'get-task-allow': False, 'beta-reports-active': True,
                'keychain-access-groups': [ios_profile.TEAM_ID + '.*'],
            },
        }
        import hashlib
        self.certificate = patch.object(ios_profile, 'CERTIFICATE_SHA1', hashlib.sha1(b'fixture-certificate').hexdigest().upper())
        self.certificate.start()
        self.addCleanup(self.certificate.stop)

    def test_matching_profile(self):
        self.assertIs(ios_profile.validate_profile(self.profile), self.profile)

    def test_rejects_bad_profiles(self):
        mutations = [
            lambda p: p.update(TeamIdentifier=['OTHERTEAM1']),
            lambda p: p['Entitlements'].update({'application-identifier': 'other.app'}),
            lambda p: p['Entitlements'].update({'get-task-allow': True}),
            lambda p: p.update(ProvisionedDevices=['a-test-phone']),
            lambda p: p.update(ProvisionsAllDevices=True),
            lambda p: p.update(DeveloperCertificates=[b'wrong-certificate']),
            lambda p: p.update(ExpirationDate=datetime.datetime(2020, 1, 1)),
            lambda p: p['Entitlements'].update({'keychain-access-groups': ['OTHERTEAM1.*']}),
            lambda p: p['Entitlements'].update({'beta-reports-active': False}),
        ]
        for mutation in mutations:
            profile = copy.deepcopy(self.profile)
            mutation(profile)
            with self.subTest(profile=profile), self.assertRaises(ValueError):
                ios_profile.validate_profile(profile)


if __name__ == '__main__':
    unittest.main()
