"""commit.py PR flow against stub git and gh executables (run: python3 agent_toolchains/code/commit_test.py)."""
import os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
GIT = '''#!/bin/sh
echo "git $*" >> "$STUB_LOG"
case "$1" in
  rev-parse) if [ "$2" = --verify ]; then case " $STUB_LOCAL " in *" ${4#refs/heads/} "*) exit 0;; esac; exit 1; fi; echo "$STUB_BRANCH";;
  ls-remote) case " $STUB_REMOTE " in *" $4 "*) echo "abc refs/heads/$4";; esac;;
  status) printf ' M README.md\\n M firebase.json\\n';;
  log) echo "abc1234 msg";;
esac
exit 0
'''
GH = '''#!/bin/sh
echo "gh $*" >> "$STUB_LOG"
case "$2" in
  list) echo "$STUB_PR";;
  create) echo "https://github.com/x/y/pull/7";;
  merge) [ -n "$STUB_MERGE_ERR" ] && { echo "$STUB_MERGE_ERR" >&2; exit 1; };;
esac
exit 0
'''


class Flow(unittest.TestCase):
    def run_commit(self, *args, branch='pointer-dev', pr='', merge_err='', local='', remote=''):
        d = tempfile.mkdtemp()
        for n, body in (('git', GIT), ('gh', GH), ('python3', '#!/bin/sh\nexit 0\n')):  # python3 stands in for verify.py
            p = os.path.join(d, n)
            with open(p, 'w') as f:
                f.write(body)
            os.chmod(p, 0o755)
        log = os.path.join(d, 'log')
        env = dict(os.environ, PATH=d + ':' + os.environ['PATH'], STUB_LOG=log, STUB_BRANCH=branch,
                   STUB_PR=pr, STUB_MERGE_ERR=merge_err, STUB_LOCAL=local, STUB_REMOTE=remote)
        r = subprocess.run([sys.executable, os.path.join(HERE, 'commit.py'), *args],
                           capture_output=True, text=True, env=env)
        calls = []
        if os.path.exists(log):
            with open(log) as f:
                calls = f.read().splitlines()
        return r, calls

    def test_pointer_dev_makes_branch_pr_and_automerge(self):
        r, c = self.run_commit('-m', 'Fix: the Thing! now', 'README.md')
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        sw = [x for x in c if x.startswith('git switch -c agent/fix-the-thing-now-')]
        self.assertEqual(len(sw), 1, c)
        br = sw[0].split()[-1]
        self.assertRegex(br, r'^agent/[a-z0-9-]{1,40}-\d{8}$')
        self.assertIn(f'git push -q -u origin {br}', c)
        self.assertTrue(any(x.startswith('gh pr create --base pointer-dev --head ' + br) for x in c))
        self.assertIn(f'gh pr merge --auto --squash {br}', c)
        self.assertNotIn('--admin', ' '.join(c))
        self.assertIn('pull/7', r.stdout)

    def test_no_verify_flag_is_gone(self):
        r, c = self.run_commit('--no-verify', '-m', 'x', 'README.md')
        self.assertEqual(r.returncode, 2)
        self.assertFalse(any(x.startswith('git commit') for x in c))

    def test_branch_name_collision_gets_suffix(self):
        import datetime
        base = f'agent/x-{datetime.date.today():%Y%m%d}'
        r, c = self.run_commit('-m', 'x', 'README.md', local=base, remote=base + '-2')
        self.assertIn(f'git switch -c {base}-3', c, c)

    def test_owner_paths_unescapes_spaces(self):
        sys.path.insert(0, HERE)
        import commit
        old = commit.ROOT
        commit.ROOT = tempfile.mkdtemp()
        os.makedirs(os.path.join(commit.ROOT, '.github'))
        with open(os.path.join(commit.ROOT, '.github', 'CODEOWNERS'), 'w') as f:
            f.write('/security\\ audit/ @o\n')
        try:
            self.assertEqual(commit.owner_paths(['security audit/a.md', 'x.md']), ['security audit/a.md'])
        finally:
            commit.ROOT = old

    def test_existing_pr_reused(self):
        r, c = self.run_commit('-m', 'x', 'README.md', branch='agent/x-20260101', pr='https://github.com/x/y/pull/3')
        self.assertFalse(any('gh pr create' in x for x in c))
        self.assertFalse(any('git switch' in x for x in c))
        self.assertIn('pull/3', r.stdout)

    def test_auto_merge_off_message(self):
        r, c = self.run_commit('-m', 'x', 'README.md', branch='agent/x', merge_err='Auto merge is not allowed for this repository')
        self.assertEqual(r.returncode, 0)
        self.assertIn('auto-merge is off: run tools/state/github_rules.sh --apply (owner)', r.stdout)

    def test_refuses_master(self):
        for b in ('master', 'pointer-beta'):
            r, c = self.run_commit('-m', 'x', 'README.md', branch=b)
            self.assertEqual(r.returncode, 2)
            self.assertFalse(any(x.startswith('git commit') for x in c))

    def test_no_pr(self):
        r, c = self.run_commit('-m', 'x', 'README.md', '--no-pr')
        self.assertEqual(r.returncode, 0)
        self.assertTrue(any(x.startswith('git push') for x in c))
        self.assertFalse(any(x.startswith('gh') for x in c))

    def test_codeowners_note(self):
        r, c = self.run_commit('-m', 'x', 'firebase.json')
        self.assertIn('waits for the owner', r.stdout)


if __name__ == '__main__':
    unittest.main()
