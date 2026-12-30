"""Independent pypdf check. Supply the output root printed by Tests/test.sh --corpus."""
import sys
from pathlib import Path

from pypdf import PdfReader


def globals_stream(image):
    params = image.get('/DecodeParms')
    if params is not None and '/JBIG2Globals' in params.get_object():
        return params.get_object()['/JBIG2Globals']._data
    return None


def compare_mask(source, output, number):
    # The 538-page IA fixture uses one SMask per page. Its cover stays in colour.
    mask = source['/Resources']['/XObject']['/fzImg1']['/SMask']
    image = output['/Resources']['/XObject'][f'/Im{number}']
    assert mask['/Filter'] == image['/Filter'] == '/JBIG2Decode'
    assert mask._data == image._data, f'Mask data differs on page {number}'
    assert globals_stream(mask) == globals_stream(image), f'Globals differ on page {number}'
    assert list(image['/Decode']) == [1, 0]
    for tag in ['/Width', '/Height', '/BitsPerComponent']:
        assert image[tag] == mask[tag]


def check_file(source, target, scan):
    with target.open('rb') as stream:
        stream.seek(-100, 2)
        assert stream.read().rstrip().endswith(b'%%EOF'), target
        stream.seek(0)
        result = PdfReader(stream)
        assert len(result.pages) == len(source.pages), target
        masks = 0
        for i, page in enumerate(result.pages):
            assert page.mediabox.width > 0 and page.mediabox.height > 0
            assert page.get_contents() is not None, (target, i + 1)
            if scan and i and len(source.pages) == 538:
                compare_mask(source.pages[i], page, i + 1)
                masks += 1
        return masks


if __name__ == '__main__':
    inputs = Path(__file__).resolve().parents[1] / '测试用例'
    out = Path(sys.argv[1]) / 'outputs'
    files = sorted(f for f in inputs.iterdir() if f.suffix.lower() == '.pdf')
    assert len(files) >= 13
    pages = masks = 0
    for index, path in enumerate(files):
        source = PdfReader(path)
        for op in ['bookmarks', 'structure', 'scan']:
            target = out / f'sample-{index}' / f'{op}.pdf'
            masks += check_file(source, target, op == 'scan')
            pages += len(source.pages)
    assert masks >= 537 and pages >= 2367
    print(f'Checked {pages} output pages and {masks} JBIG2 masks.')
