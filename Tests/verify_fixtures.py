"""Optional independent checks using pypdf and OpenSSL. Pass test output root."""
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from pypdf import PdfReader

fixtures = Path(__file__).resolve().parent / 'Fixtures'


def verify_cms():
    # Verify the detached CMS over both signed ranges, without trusting a test CA.
    signed = (fixtures / 'signed.pdf').read_bytes()
    match = re.search(rb'/ByteRange\s*\[\s*0\s+(\d+)\s+(\d+)\s+(\d+)\s*\]', signed)
    a, b, size = map(int, match.groups())
    assert b + size == len(signed) and signed[a:a+1] == b'<' and signed[b-1:b] == b'>'
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / 'signature.der').write_bytes(bytes.fromhex(signed[a+1:b-1].decode()))
        data = signed[:a] + signed[b:]
        for contents, valid in [(data, True), (data.replace(b'%PDF', b'%XDF', 1), False)]:
            (root / 'content').write_bytes(contents)
            result = subprocess.run(['openssl', 'cms', '-verify', '-binary', '-noverify',
                                     '-inform', 'DER', '-in', 'signature.der', '-content', 'content'],
                                    cwd=root, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            assert (result.returncode == 0) == valid, result.stderr
    print('CMS integrity verified. Modified copy rejected. No trust-chain assertion.')


def verify_features(path, edited):
    doc = PdfReader(path)
    fields = doc.get_fields()
    assert fields['contact']['/V'] == 'Leaf' and fields['consent']['/V'] == '/Yes'
    assert fields['paper']['/V'] == 'A4' and len(fields) == 3
    annotations = [ref.get_object() for ref in doc.pages[1]['/Annots']]
    assert {a['/Subtype'] for a in annotations} >= {'/Ink', '/Link', '/Highlight', '/Widget'}
    scale = 1 if edited else 0.5
    def annotation(kind):
        return next(a for a in annotations if a['/Subtype'] == kind)
    assert annotation('/Highlight')['/QuadPoints'] == [v * scale for v in [20, 200, 120, 200, 20, 180, 120, 180]]
    assert annotation('/Ink')['/InkList'][0] == [v * scale for v in [20, 20, 40, 80, 70, 40]]
    assert list(annotation('/Link')['/Rect']) == [v * scale for v in [20, 220, 160, 250]]
    assert str(annotation('/Link')['/A']['/URI']) == 'https://example.org/test'
    first = doc.root_object['/Outlines']['/First']
    assert first['/Title'] == ('Renamed' if edited else 'Heading')
    dest = first['/Dest']
    assert dest[0].idnum == doc.pages[2 if edited else 0].indirect_reference.idnum
    assert dest[1:] == ['/XYZ', 15, 250, 1.5] and first['/F'] == 2
    assert first['/Next']['/A']['/URI'] == 'https://example.org/outline'
    assert first['/Next']['/Next']['/A']['/D'][1:] == ['/FitH', 171]
    assert first['/Next']['/Next']['/Next']['/Dest'] == 'focus'
    assert 'focus' in doc.named_destinations
    print('Verified form values, annotation geometry, special destinations and actions in', path.name)


if __name__ == '__main__':
    verify_cms()
    out = Path(sys.argv[1]) / 'outputs'
    verify_features(out / 'features-edited.pdf', True)
    verify_features(out / 'features-optimized.pdf', False)

    for name, scale in [('features-retargeted.pdf', 1), ('features-resized.pdf', 0.5)]:
        doc = PdfReader(out / name)
        first = doc.root_object['/Outlines']['/First']
        goto = first['/Next']['/Next']
        xyz, local, moved = first['/Dest'], goto['/A']['/D'], goto['/Next']['/Dest']
        assert all(a[0].idnum == doc.pages[1].indirect_reference.idnum for a in [xyz, local, moved])
        assert xyz[1:] == ['/XYZ', 15*scale, 250*scale, 1.5]
        assert local[1:] == ['/FitH', 171*scale] and moved[1:] == ['/FitH', 400*scale]
        original = doc.named_destinations['focus']
        assert original.top == 400 and doc.get_destination_page_number(original) == 2
        print('Verified moved and scaled bookmark coordinates and unmodified shared destination in', name)
