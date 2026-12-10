import contextlib
import io
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import config

RELEASE = """env:
  # Kept on pointer-dev only.
  DEV_ONLY: >-
    test tools
    CLAUDE.md

jobs:
"""
FLUTTER = "steps:\n  - uses: subosito/flutter-action@v2\n    with:\n      %s\n      cache: true\n"


def put(path, text, mode='w'):
    with open(path, mode) as f:
        f.write(text)


def tree(flutter='flutter-version: 3.47.5', dev_only=('test', 'tools', 'CLAUDE.md'), owners=True, paths=('a/**', 'b c.txt')):
    d = tempfile.mkdtemp()
    os.makedirs(d + '/.github/workflows')
    put(d + '/.github/workflows/release.yml', RELEASE)
    put(d + '/.github/workflows/x.yml', FLUTTER % flutter)
    cfg = {'toolchain': {'flutter': '3.47.5'}, 'repo': {'dev_only': list(dev_only)},
           'github': {'owner': 'o', 'locked_paths': list(paths)}}
    if owners:
        put(d + '/.github/CODEOWNERS', config.codeowners(cfg))
    return cfg, d


class T(unittest.TestCase):
    def test_flutter_pin(self):
        self.assertEqual(config.check_flutter_pins(*tree()), [])
        self.assertEqual(len(config.check_flutter_pins(*tree('flutter-version: 3.0.0'))), 1)
        self.assertEqual(len(config.check_flutter_pins(*tree('channel: stable'))), 1)

    def test_node_pin(self):
        cfg, d = tree()
        cfg['toolchain']['node'] = '22'
        self.assertEqual(config.check_node_pins(cfg, d), [])
        put(d + '/.github/workflows/n.yml', '      - uses: actions/setup-node@v4\n        with:\n          node-version: 20\n')
        self.assertEqual(len(config.check_node_pins(cfg, d)), 1)

    def test_dev_only(self):
        self.assertEqual(config.check_dev_only(*tree()), [])
        self.assertEqual(len(config.check_dev_only(*tree(dev_only=('test',)))), 1)

    def test_codeowners_file(self):
        self.assertEqual(config.check_codeowners(*tree()), [])
        cfg, d = tree()
        put(d + '/.github/CODEOWNERS', '/x @o\n', 'a')
        self.assertEqual(len(config.check_codeowners(cfg, d)), 1)
        self.assertEqual(len(config.check_codeowners(*tree(owners=False))), 1)

    def test_codeowners_conversion(self):
        self.assertEqual(config.codeowner_pattern('server/**'), '/server/')
        self.assertEqual(config.codeowner_pattern('security audit/x.md'), '/security\\ audit/x.md')
        self.assertEqual(config.codeowner_pattern('firebase.json'), '/firebase.json')

    def test_schema(self):
        self.assertIn('missing section/key: project', config.check_schema({}))

    def test_duplicate_debt_ids(self):
        self.assertEqual(config.check_debts({'debts': [{'id': 'A-1'}, {'id': 'B-1'}]}), [])
        self.assertEqual(config.check_debts({'debts': [{'id': 'A-1'}, {'id': 'A-1'}]}), ['debts.toml: duplicate debt id A-1'])

    def test_get_debts_reads_debts_toml(self):
        self.assertTrue(all('id' in d for d in config.load()['debts']))

    def test_load_merges_all_files(self):
        cfg = config.load()
        self.assertIn('baseline', cfg['analyzer'])        # ratchet.toml
        self.assertIn('annotations', cfg['docs'])         # docs/annotations.toml
        self.assertIn('caps', cfg['docs'])                # pointer.toml
        self.assertIsInstance(cfg['features_in_progress'], list)  # debts.toml

    def test_check_files_flags_misplaced_keys(self):
        d = tempfile.mkdtemp()
        os.makedirs(d + '/docs')
        put(d + '/pointer.toml', '[project]\n[ratchet]\ncycles = 1\n[docs]\ncaps = {}\ncommands = []\n')
        put(d + '/ratchet.toml', '[ratchet]\n')
        put(d + '/docs/annotations.toml', '[docs]\ncommands = []\nannotations = {}\n')
        put(d + '/debts.toml', 'debts = []\nfeatures_in_progress = []\n')
        got = config.check_files(d)
        self.assertEqual(len(got), 2, got)
        self.assertTrue(any('ratchet belongs in ratchet.toml' in p for p in got))
        self.assertTrue(any('[docs] must hold exactly' in p for p in got))

    def test_real_files_are_clean(self):
        self.assertEqual(config.check_files(config.ROOT), [])

    def test_get(self):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            config.main(['config.py', 'get', 'toolchain.flutter'])
        self.assertEqual(buf.getvalue().strip(), '"%s"' % config.load()['toolchain']['flutter'])


if __name__ == '__main__':
    unittest.main()
