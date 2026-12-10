import os, sys, unittest
sys.path.insert(0, os.path.dirname(__file__))
import precommit as p

K = 'AI' + 'za' + 'A' * 35
GH = 'gh' + 'p_' + 'a' * 36
STUDENT = 'f2023' + '1234@goa.bits-pilani.ac.in'


def diff(path, *lines):
    return f'--- a/{path}\n+++ b/{path}\n@@ -1,0 +5,{len(lines)} @@\n' + ''.join(f'+{l}\n' for l in lines)


class Hook(unittest.TestCase):
    def test_forbidden(self):
        f, a = ['bugs/*', '*.png', 'build/*'], ['ui_sheet/ui_sheet.png']
        self.assertEqual(p.forbidden_files(['lib/a.dart', 'ui_sheet/ui_sheet.png'], f, a), [])
        out = p.forbidden_files(['bugs/x.md', 'shot.png', 'lib/a.dart'], f, a)
        self.assertEqual(len(out), 2)
        self.assertTrue(out[0].startswith('bugs/x.md:1:'))

    def test_secrets_rejected(self):
        for bad in [K, GH, 'x = "sk-' + 'a' * 24 + '"', '-----BEGIN RSA PRIV' + 'ATE KEY-----', '"private_' + 'key": "x"']:
            out = p.scan_diff(diff('lib/a.dart', 'ok', bad))
            self.assertEqual(len(out), 1, bad)
            self.assertTrue(out[0].startswith('lib/a.dart:6:'), out)

    def test_clean_diff_accepted(self):
        self.assertEqual(p.scan_diff(diff('lib/a.dart', 'final x = 1;', 'var ask = "task-force";')), [])

    def test_student_email(self):
        self.assertEqual(len(p.scan_diff(diff('docs/a.md', 'mail ' + STUDENT))), 1)
        for ok in ['test/a.dart', 'test_env/accounts.json', 'tools/test_env/seed.mjs']:
            self.assertEqual(p.scan_diff(diff(ok, STUDENT)), [], ok)

    def test_line_marker_and_new_paths(self):
        self.assertEqual(p.scan_diff(diff('lib/a.dart', '// ' + STUDENT + ' pii-ok')), [])
        self.assertEqual(len(p.scan_diff(diff('lib/a.dart', 'x = "' + K + '" pii-ok'))), 1)  # no marker for secrets
        for ok in ['agent_toolchains/ui_check/baseline/a.json', 'lib/core/env/test_accounts.g.dart', 'tools/prod_mirror/fixtures/a.json']:
            self.assertEqual(p.scan_diff(diff(ok, STUDENT)), [], ok)

    def test_pii_ok_comment_only_and_exact_secret_files(self):
        self.assertEqual(p.scan_diff(diff('a.py', '# ' + STUDENT + ' pii-ok')), [])
        self.assertEqual(p.scan_diff(diff('a.md', '<!-- ' + STUDENT + ' pii-ok -->')), [])
        self.assertEqual(len(p.scan_diff(diff('a.py', 'x = "' + STUDENT + '"  # pii-ok'))), 1)  # code line: marker ignored
        self.assertEqual(len(p.scan_diff(diff('lib/firebase_options_evil.dart', K))), 1)
        self.assertEqual(p.scan_diff(diff('lib/firebase_options.dart', K)), [])

    def test_range_mode(self):
        import subprocess, tempfile
        d = tempfile.mkdtemp()
        g = lambda *a: subprocess.run(['git', '-C', d, '-c', 'user.name=t', '-c', 'user.email=t@t', *a], check=True, capture_output=True, text=True)
        g('init', '-q', '-b', 'main')
        with open(os.path.join(d, 'a.txt'), 'w') as f:
            f.write('x\n')
        g('add', '.'); g('commit', '-qm', 'a')
        os.makedirs(os.path.join(d, 'bugs'))
        with open(os.path.join(d, 'bugs', 'b.md'), 'w') as f:
            f.write(K + '\n')
        g('add', '.'); g('commit', '-qm', 'b')
        old = p.ROOT
        p.ROOT = d
        try:
            out = p.range_problems('HEAD~1...HEAD', {'forbidden': ['bugs/*'], 'allowed': []})
            clean = p.range_problems('HEAD...HEAD', {'forbidden': ['bugs/*'], 'allowed': []})
        finally:
            p.ROOT = old
        self.assertEqual(len(out), 2, out)  # forbidden path + key
        self.assertEqual(clean, [])

    def test_every_tracked_line_is_clean(self):
        files = p.git('ls-files').splitlines()
        hits = []
        for f in files:
            try:
                with open(os.path.join(p.ROOT, f), encoding='utf-8') as fh:
                    text = fh.read().splitlines()
            except (OSError, UnicodeDecodeError):
                continue
            hits += p.scan_diff(f'+++ b/{f}\n@@ -0,0 +1 @@\n' + ''.join(f'+{l}\n' for l in text))
        self.assertEqual(hits[:5], [])

    def test_removed_lines_ignored(self):
        d = f'--- a/x\n+++ b/x\n@@ -1,1 +0,0 @@\n-{K}\n'
        self.assertEqual(p.scan_diff(d), [])

    def test_reformat(self):
        legacy = {'lib/main.dart'}
        big = '90\t85\tlib/main.dart\n'
        small = '5\t3\tlib/main.dart\n'
        self.assertEqual(len(p.reformat_problems(big, {'lib/main.dart': 100}, legacy)), 1)
        self.assertEqual(p.reformat_problems(small, {'lib/main.dart': 100}, legacy), [])
        self.assertEqual(p.reformat_problems('90\t85\tlib/other.dart\n', {}, legacy), [])


if __name__ == '__main__':
    unittest.main()
