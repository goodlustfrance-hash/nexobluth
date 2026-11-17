"""Validate the packaged ZIP and 16 KiB ELF compatibility, not just ZIP offsets."""
from pathlib import Path
import struct
import zipfile

root = Path(__file__).resolve().parent.parent
apk = root / 'artifacts/NexoBluth-v2.2-android.apk'
with zipfile.ZipFile(apk) as archive:
    assert archive.testzip() is None, 'Corrupt APK ZIP'
    libraries = [n for n in archive.namelist() if n.startswith('lib/') and n.endswith('.so')]
    abis = {n.split('/')[1] for n in libraries}
    assert abis == {'arm64-v8a', 'armeabi-v7a', 'x86_64'}, abis
    for abi in abis:
        for library in ('libapp.so', 'libflutter.so', 'libopus.so'):
            assert f'lib/{abi}/{library}' in libraries, (abi, library)
    for name in libraries:
        blob = archive.read(name)
        assert blob[:4] == b'\x7fELF' and blob[5] == 1, name
        is64 = blob[4] == 2
        phoff = struct.unpack_from('<Q' if is64 else '<I', blob, 32 if is64 else 28)[0]
        size, count = struct.unpack_from('<HH', blob, 54 if is64 else 42)
        alignments = []
        for i in range(count):
            offset = phoff + i * size
            if struct.unpack_from('<I', blob, offset)[0] == 1:
                alignments.append(struct.unpack_from('<Q' if is64 else '<I', blob, offset + (48 if is64 else 28))[0])
        assert alignments, name
        if is64:
            assert min(alignments) >= 16384, (name, alignments)
        if name.endswith('/libopus.so'):
            print(f'{name}: ELF LOAD alignment {min(alignments)} bytes')
    print(f'ZIP intact; {len(libraries)} native libraries; all 64-bit ELF LOAD alignments >= 16 KiB.')
