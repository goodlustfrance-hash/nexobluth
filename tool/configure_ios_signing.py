"""Set signing in the three existing Runner build configurations only."""
from pathlib import Path
import re
import sys

from ios_profile import BUNDLE_ID, TEAM_ID


def configured_project(source, profile_uuid):
    if not re.fullmatch(r'[0-9a-fA-F-]{36}', profile_uuid):
        raise ValueError('Invalid profile UUID')
    # The exact Bundle ID occurs once per Runner configuration, never in Pods or RunnerTests.
    pattern = re.compile(r'^([\t ]*)PRODUCT_BUNDLE_IDENTIFIER = ' + re.escape(BUNDLE_ID) + r';$', re.MULTILINE)
    if len(pattern.findall(source)) != 3:
        raise ValueError('Expected exactly three Runner configurations; inspect the project before signing')
    def settings(match):
        indent = match.group(1)
        return match.group(0) + '\n' + '\n'.join(indent + line for line in [
            f'DEVELOPMENT_TEAM = {TEAM_ID};',
            'CODE_SIGN_STYLE = Manual;',
            '"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";',
            f'"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]" = "{profile_uuid}";',
        ])
    if 'PROVISIONING_PROFILE_SPECIFIER' in source:
        raise ValueError('Project already has a profile override; start from a clean checkout')
    return pattern.sub(settings, source)


if __name__ == '__main__':
    path = Path('ios/Runner.xcodeproj/project.pbxproj')
    path.write_text(configured_project(path.read_text(), sys.argv[1]))
    print('Runner configured for manual App Store signing; other targets unchanged.')
