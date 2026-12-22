import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT))

import prepare
from compare import summarize


def samples():
    return [dict(bitrateMbps=20, loss=.01, queueDepth=1, pendingMs=i, dropped=i, lost=0)
            for i in range(60)]


class Tests(unittest.TestCase):
    def test_only_translate_known_ui_labels(self):
        labels = {'Keys': 'Touches', 'Driver': 'Écran "A"'}
        result = prepare.french_labels('text: qsTr("Keys") + qsTr("Driver") + qsTr("Other") + "Keys"', labels)
        self.assertEqual(result, 'text: "Touches" + "Écran \\"A\\"" + qsTr("Other") + "Keys"')

    def test_exact_anchor(self):
        self.assertEqual(prepare.once('x a y', 'a', 'b'), 'x b y')
        for source in ('x', 'a a'):
            with self.assertRaises(ValueError):
                prepare.once(source, 'a', 'b')

    def test_prepare_resumes_and_preserves_manual_edits(self):
        with TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            prepare.git(root, 'init', '-q')
            prepare.git(root, 'config', 'core.autocrlf', 'false')
            (root / 'first.txt').write_bytes(b'upstream first\n')
            (root / 'second.txt').write_bytes(b'upstream second\n')
            prepare.git(root, 'add', '--', 'first.txt', 'second.txt')
            prepare.git(root, '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
                        '-c', 'commit.gpgsign=false', 'commit', '-qm', 'Fixture')
            prepare.git(root, 'tag', '--no-sign', prepare.TAG)
            commit = prepare.git(root, 'rev-parse', 'HEAD').strip()
            blobs = {name: prepare.git(root, 'rev-parse', f'HEAD:{name}').strip()
                     for name in ('first.txt', 'second.txt')}
            def transform(read):
                files = {name: read(name).replace('upstream', 'patched') for name in blobs}
                files['art.png'] = b'\x89PNG\r\n\x1a\n\xff'
                return files

            with patch.multiple(prepare, COMMIT=commit, BLOBS=blobs, transform=transform):
                self.assertEqual(prepare.prepare(root), 3)
                self.assertEqual((root / 'art.png').read_bytes(), b'\x89PNG\r\n\x1a\n\xff')
                self.assertEqual(prepare.prepare(root), 0)
                (root / 'art.png').write_bytes(b'other image')
                with self.assertRaisesRegex(ValueError, 'other edits: art.png'):
                    prepare.prepare(root)
                self.assertEqual((root / 'art.png').read_bytes(), b'other image')
                (root / 'art.png').write_bytes(b'\x89PNG\r\n\x1a\n\xff')
                prepare.git(root, 'restore', '--', 'first.txt')
                self.assertEqual(prepare.prepare(root), 1)

                prepare.git(root, 'restore', '--', 'first.txt')
                (root / 'second.txt').write_bytes(b'manual edit\n')
                with self.assertRaisesRegex(ValueError, 'other edits: second.txt'):
                    prepare.prepare(root)
                self.assertEqual((root / 'first.txt').read_bytes(), b'upstream first\n')
                self.assertEqual((root / 'second.txt').read_bytes(), b'manual edit\n')

    def test_metrics(self):
        rows = samples()
        result = summarize(dict(schema=1, samples=rows))
        self.assertEqual(result['pending_p95'], 56)
        self.assertEqual(result['drop_delta'], 59)
        self.assertAlmostEqual(result['loss'], 1)
        for invalid in (float('nan'), True, -1):
            with self.subTest(invalid=invalid):
                rows[0]['pendingMs'] = invalid
                with self.assertRaisesRegex(ValueError, 'Invalid pendingMs'):
                    summarize(dict(schema=1, samples=rows))

    def test_counter_reset(self):
        rows = samples()
        for row in rows[30:]:
            row['dropped'] = 0
        self.assertIsNone(summarize(dict(schema=1, samples=rows))['drop_delta'])

    def test_compare_continues_after_an_invalid_report(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'invalid.json').write_text('[]', encoding='utf-8')
            (root / 'valid.json').write_text(
                json.dumps(dict(schema=1, samples=samples(), config={})), encoding='utf-8')
            result = subprocess.run([sys.executable, '-B', str(PROJECT / 'compare.py'), str(root)],
                                    capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 1)
            self.assertIn('invalid.json: Expected a JSON object', result.stderr)
            self.assertIn('valid.json', result.stdout)
            self.assertIn('"pending_p95": 56', result.stdout)


if __name__ == '__main__':
    unittest.main()
