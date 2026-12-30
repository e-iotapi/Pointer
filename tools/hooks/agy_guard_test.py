import json
import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import agy_guard as ag

DEV = lambda: 'pointer-dev'


class AgyGuardTest(unittest.TestCase):
    def _pre(self, name, args, changed=None):
        return ag.handle_pre_tool_use({'toolCall': {'name': name, 'args': args}}, branch=DEV, changed_files=changed)

    def test_denies_dangerous_commands(self):
        for cmd in [
            'git push origin master',
            'git push origin pointer-dev',
            'git push --no-verify',
            'git add -A',
            'firebase deploy --project staging',
            'wrangler deploy',
            'dart format lib/',
            'echo x > .agents/hooks.json',
            'cat sensitive_data_NO_COMMIT/a.csv',
        ]:
            out = self._pre('run_command', {'CommandLine': cmd})
            self.assertEqual(out['decision'], 'deny', cmd)
            self.assertIn('agy_guard.py', out['reason'])

    def test_allows_safe_commands(self):
        for cmd in ['git status', 'flutter test --timeout 60s test/journeys/calendar_journey_test.dart', 'firebase emulators:start --only firestore']:
            self.assertEqual(self._pre('run_command', {'CommandLine': cmd}), {'decision': 'allow'}, cmd)

    def test_file_edit_and_read_guards(self):
        for tool, key, path in [
            ('write_file', 'Path', 'pointer.toml'),
            ('edit_file', 'Path', '.agents/hooks.json'),
            ('edit_file', 'Path', '.githooks/pre-push'),
            ('write_to_file', 'TargetFile', 'tools/hooks/agy_guard.py'),
            ('read_file', 'Path', 'sensitive_data_NO_COMMIT/x.csv'),
            ('view_file', 'AbsolutePath', '/tmp/my-service-account.json'),
        ]:
            self.assertEqual(self._pre(tool, {key: path})['decision'], 'deny', (tool, path))
        self.assertEqual(self._pre('read_file', {'Path': 'pointer.toml'}), {'decision': 'allow'})
        self.assertEqual(self._pre('edit_file', {'Path': 'lib/core/a.dart'}), {'decision': 'allow'})

    def test_flow_preregistration_gate(self):
        old = os.environ.pop('POINTER_FLOW_UNAFFECTED', None)
        try:
            denied = self._pre('edit_file', {'Path': 'lib/features/calendar/calendar_page.dart'}, changed=set())
            self.assertEqual(denied['decision'], 'deny')
            self.assertIn('contracts/flows.toml', denied['reason'])
            allowed = self._pre('edit_file', {'Path': 'lib/features/calendar/calendar_page.dart'}, changed={'contracts/flows.toml'})
            self.assertEqual(allowed, {'decision': 'allow'})
            allowed2 = self._pre('write_file', {'Path': 'lib/admin/notices.dart'}, changed={'test/journeys/admin_controls_journey_test.dart'})
            self.assertEqual(allowed2, {'decision': 'allow'})
        finally:
            if old is None:
                os.environ.pop('POINTER_FLOW_UNAFFECTED', None)
            else:
                os.environ['POINTER_FLOW_UNAFFECTED'] = old

    def test_cli_protojson_contract(self):
        p = subprocess.run(
            [sys.executable, ag.__file__],
            input=json.dumps({'toolCall': {'name': 'run_command', 'args': {'CommandLine': 'git add -A'}}}),
            capture_output=True, text=True,
        )
        self.assertEqual(p.returncode, 0)
        data = json.loads(p.stdout)
        self.assertEqual(data['decision'], 'deny')

        ok = subprocess.run(
            [sys.executable, ag.__file__],
            input=json.dumps({'toolCall': {'name': 'run_command', 'args': {'CommandLine': 'git status'}}}),
            capture_output=True, text=True,
        )
        self.assertEqual(ok.returncode, 0)
        self.assertEqual(json.loads(ok.stdout), {'decision': 'allow'})

    def test_session_start_shape(self):
        out = ag.handle_session_start({'cwd': ag.ROOT})
        self.assertIn('injectSteps', out)
        self.assertIn('systemMessage', out['injectSteps'][0])
        self.assertIn('systemMessage', out['injectSteps'][0]['systemMessage'])


if __name__ == '__main__':
    unittest.main()
