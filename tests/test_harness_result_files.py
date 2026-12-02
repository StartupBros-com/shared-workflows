"""Keep the fake CLI and real temporary Git trace readers in sync."""

import json
import unittest

from autopilot_harness import make_real_git_harness, make_shell_harness


class HarnessResultFilesTests(unittest.TestCase):
    def test_both_harnesses_read_the_same_result_file_formats(self):
        shell = make_shell_harness(self)
        real_git = make_real_git_harness(self, {"src/app.ts": "fixture\n"})
        for harness in (shell, real_git):
            with self.subTest(harness=type(harness).__name__):
                self.assertEqual(harness.calls(), [])
                with self.assertRaises(FileNotFoundError):
                    harness.outputs()

                harness.calls_path.write_text('["git", "status"]\n["git", "show", "HEAD"]\n')
                harness.output.write_text("outcome=old\noutcome=latest=value\nempty=\n")
                self.assertEqual(harness.calls(), [["git", "status"], ["git", "show", "HEAD"]])
                self.assertEqual(harness.outputs(), {"outcome": "latest=value", "empty": ""})

                harness.calls_path.write_text("not JSON\n")
                harness.output.write_text("missing separator\n")
                with self.assertRaises(json.JSONDecodeError):
                    harness.calls()
                with self.assertRaises(ValueError):
                    harness.outputs()
