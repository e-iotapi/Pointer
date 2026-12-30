import os, sys, unittest
sys.path.insert(0, os.path.dirname(__file__))
import claude_guard as g

DEV = lambda: 'pointer-dev'
MASTER = lambda: 'master'
BLOCK = [
    'git push --no-verify', 'git push origin pointer-dev --no-verify', 'git commit -m "x" --no-verify',
    'git commit -nm "x"', 'git -C /tmp/x commit -n', 'git push origin master', 'git push origin HEAD:master',
    'git push -f origin pointer-beta', 'git push origin +HEAD:refs/heads/master', 'git push --all',
    'git add -A', 'git add .', 'git add --all', 'git add -Av', 'echo hi && git add . && git status',
    'gh pr merge 5 --admin --squash', 'gh pr merge --admin 5', 'gh auth switch', 'gh auth login',
    'gh api -X PATCH repos/e-iotapi/Pointer -f private=false', 'gh api repos/o/r/rulesets -f name=x',
    'gh api --method=DELETE /repos/o/r/branches/master/protection', 'gh api repos/o/r/branches/master/protection -XPUT --input x.json',
    'firebase deploy', 'firebase deploy --only firestore:rules --project default',
    'firebase deploy --project=cgpa-calculator-fb90c --only hosting',
    'wrangler deploy', 'cd server && npx wrangler secret put FIREBASE_SA', 'wrangler pages deploy site',
    'dart format lib/', 'dart format .', 'dart format lib/main.dart', 'dart format',
    'bash -c "git push --no-verify"', 'ls; (git add -A)', 'echo $(git push origin master)',
    'cat sensitive_data_NO_COMMIT/a.csv', 'cat keys/my-service-account-1.json',
    'env -i git push --no-verify', 'env FOO=1 git add -A', 'sudo -u bob git push origin master', 'nice -n 5 git add .',
    'time -p git push --no-verify', 'env -u X sudo -u y git push origin master',
    'git commit -a -m x', 'git commit --all -m x', 'git commit -am "x"', 'git commit -m x -a', 'git commit .', 'git commit -m x .',
    'dart format lib', 'dart format lib/ test/a.dart', 'dart format lib/home_page.dart', 'dart format ./lib/sync.dart',
    'git push origin pointer-dev', 'git push', 'git push origin HEAD', 'git push origin HEAD:pointer-dev', 'git push -u origin pointer-dev',
    'gh pr merge 5 --squash', 'gh pr merge 5', 'gh pr merge 5 --auto --admin', 'gh pr review 5 --approve', 'gh pr review 5 -a -b ok',
    'gh api repos/o/r/issues -X POST', 'gh api repos/o/r/issues --method POST', 'gh api repos/o/r/x -f a=b', 'gh api repos/o/r/x -F a=b',
    'gh api repos/o/r/x --field a=b', 'gh api x --raw-field a=b', 'gh api x --input f.json', 'gh api graphql -f query=x', 'gh api /graphql',
    'git -c core.hooksPath=/dev/null commit -m x', 'git -c Core.HooksPath=/x push origin agent/x', 'GIT_CONFIG_COUNT=1 git commit -m x',
    'env GIT_CONFIG_PARAMETERS="x" git status', 'export GIT_CONFIG_COUNT=1',
    'dart format lib/features', 'dart format lib/features/', 'dart format test/settings', 'dart format lib/features/settings',
    'bash -xc "git push --no-verify"', 'sh -lc "git add -A"', 'zsh -ec "git push origin master"',
    'echo $(echo $(git add -A))', 'echo $(git commit -m "$(git add -A)")', 'echo `git add -A`', 'cat <(git add -A)', '(cd x && git add -A)',
    'ls $(echo ")" ; git add -A)', 'echo "$(git add -A)"',
    'npx firebase-tools deploy', 'npx firebase-tools@15 deploy --project staging', 'pnpm dlx firebase-tools deploy', 'yarn dlx firebase-tools login',
    'firebase deploy --only hosting:staging --project staging', 'firebase functions:log', 'firebase login', 'firebase use prod',
    'wrangler secret put X', 'wrangler deploy --env staging', 'npx wrangler tail', 'wrangler kv key put a b', 'wrangler delete',
    'cat sensitive_data_NO_COMMIT', 'ls sensitive_data_NO_COMMIT/', 'ls ../x/sensitive_data_NO_COMMIT', 'cat test/fixtures/transcript.csv',
    'head test/fixtures/performance_sheet.json', 'cat /abs/p/test/fixtures/transcript.csv',
    'echo x > pointer.toml', 'echo x >.githooks/pre-commit', 'echo x | tee pointer.toml', 'echo x >> tools/hooks/claude_guard.py',
    'echo x >> pointer.toml', 'sed -i s/a/b/ .githooks/pre-commit', 'rm tools/hooks/claude_guard.py',
]
ALLOW = [
    'git status', 'git commit -m "no verify here: n"', 'git commit -m "fix on x"',
    'git push -u origin agent/x-20261210', 'git add lib/a.dart test/a_test.dart', 'git diff --cached',
    'gh pr create --base pointer-dev --title x', 'gh pr merge 5 --auto --squash', 'gh pr merge --auto --squash agent/x', 'gh api repos/o/r/pulls',
    'gh api repos/o/r/rulesets', 'gh api -X GET repos/o/r/pulls', 'gh api repos/o/r/pulls --jq .[].number', 'gh pr review 5 --comment -b hi',
    'gh pr review 5 -c -b hi', 'git -c user.name=x status', 'GIT_AUTHOR_NAME=x git status',
    'firebase emulators:start --only auth,firestore', 'firebase emulators:exec "x"', 'firebase setup:emulators:firestore', 'firebase --version',
    'firebase -V', 'firebase help', 'firebase login:list', 'firebase projects:list', 'npx firebase-tools@15 emulators:start', 'pnpm dlx firebase-tools --version',
    'wrangler dev', 'cd server && npx wrangler dev', 'wrangler deploy --dry-run', 'wrangler types', 'wrangler --version', 'wrangler whoami',
    'dart format --output=none lib/', 'dart format --output=none lib/main.dart', 'dart format -o none .', 'dart format lib/features/new',
    'bash -xc "git status"', 'bash -lc "ls"', 'echo $(git status)', 'cat <(git diff)', '(cd x && git status)', 'echo "a (b) c"', 'echo \'$(git add -A)\'',
    'echo pointer.toml > /dev/null', 'cat pointer.toml > /tmp/x', 'echo x | tee /tmp/y', 'cat test/fixtures/other.csv', 'ls sensitive_data', 'dart format lib2.dart', 'dart format test/new_test.dart',
    'dart format lib/features/new/new_screen.dart', 'dart format lib/core/new_thing.dart test/new_test.dart',
    'env -i git status', 'sudo -u bob ls', 'nice -n 5 flutter test', 'time -p git commit -m x', 'git commit -m .', 'git commit -m "msg" lib/a.dart',
    'echo x >> ratchet.toml', 'sed -i s/a/b/ debts.toml', 'echo x >> docs/annotations.toml',
    'flutter test', 'cat pointer.toml', 'grep -n toml docs/a.md | head', 'echo "git push --no-verify" > /tmp/note.txt',
    'git commit -m "$(cat <<\'EOF\'\nnever git add -A\nEOF\n)"',
]


class Guard(unittest.TestCase):
    def test_blocked(self):
        for c in BLOCK:
            self.assertIsNotNone(g.check('Bash', {'command': c}, DEV), c)

    def test_allowed(self):
        for c in ALLOW:
            self.assertIsNone(g.check('Bash', {'command': c}, DEV), c)

    def test_push_from_master_branch(self):
        self.assertIsNotNone(g.check('Bash', {'command': 'git push'}, MASTER))
        self.assertIsNotNone(g.check('Bash', {'command': 'git push origin HEAD'}, MASTER))
        self.assertIsNotNone(g.check('Bash', {'command': 'git push origin HEAD'}, DEV))
        self.assertIsNone(g.check('Bash', {'command': 'git push origin HEAD'}, lambda: 'agent/x'))
        self.assertIsNone(g.check('Bash', {'command': 'git push'}, lambda: 'agent/x'))

    def test_file_tools(self):
        for tool, path in [('Read', 'sensitive_data_NO_COMMIT/x.csv'), ('Read', '/a/b/svc-service-account.json'),
                           ('Edit', 'x/firebase-adminsdk-abc.json'), ('Edit', 'pointer.toml'), ('Write', './.githooks/pre-commit'),
                           ('Edit', '.claude/settings.json'), ('Edit', '.agents/hooks.json'), ('Write', 'tools/hooks/claude_guard.py')]:
            self.assertIsNotNone(g.check(tool, {'file_path': path}), (tool, path))
        for tool, path in [('Read', 'pointer.toml'), ('Edit', 'lib/core/a.dart'), ('Write', 'docs/topics/x.md'), ('Read', '.githooks/pre-commit'),
                           ('Read', '.agents/hooks.json'), ('Edit', 'ratchet.toml'), ('Edit', 'debts.toml'), ('Write', 'docs/annotations.toml')]:
            self.assertIsNone(g.check(tool, {'file_path': path}), (tool, path))

    def test_flow_preregistration_gate(self):
        old = os.environ.pop('POINTER_FLOW_UNAFFECTED', None)
        try:
            self.assertIsNotNone(g.check('Edit', {'file_path': 'lib/features/calendar/calendar_page.dart'}, changed_files=set()))
            self.assertIsNotNone(g.check('Write', {'file_path': 'lib/admin/notices.dart'}, changed_files={'lib/core/a.dart'}))
            self.assertIsNone(g.check('Edit', {'file_path': 'lib/features/calendar/calendar_page.dart'}, changed_files={'contracts/flows.toml'}))
            self.assertIsNone(g.check('Edit', {'file_path': 'lib/admin/notices.dart'}, changed_files={'test/journeys/admin_controls_journey_test.dart'}))
            self.assertIsNone(g.check('Edit', {'file_path': 'lib/core/a.dart'}, changed_files=set()))
            os.environ['POINTER_FLOW_UNAFFECTED'] = '1'
            self.assertIsNone(g.check('Edit', {'file_path': 'lib/features/calendar/calendar_page.dart'}, changed_files=set()))
        finally:
            if old is None:
                os.environ.pop('POINTER_FLOW_UNAFFECTED', None)
            else:
                os.environ['POINTER_FLOW_UNAFFECTED'] = old

    def test_cli_exit_code(self):
        import json, subprocess
        run = lambda c: subprocess.run([sys.executable, g.__file__], input=json.dumps({'tool_name': 'Bash', 'tool_input': {'command': c}}),
                                       capture_output=True, text=True)
        r = run('git add -A')
        self.assertEqual((r.returncode, 'Blocked' in r.stderr), (2, True))
        self.assertEqual(run('git status').returncode, 0)

    def test_sensitive_tools(self):
        for tool, path in [('Read', 'sensitive_data_NO_COMMIT'), ('Read', '/x/sensitive_data_NO_COMMIT/'), ('Read', 'test/fixtures/transcript.csv'),
                           ('Edit', 'test/fixtures/performance_sheet.json')]:
            self.assertIsNotNone(g.check(tool, {'file_path': path}), (tool, path))


if __name__ == '__main__':
    unittest.main()
