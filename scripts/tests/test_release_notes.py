import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "release_notes.py"
SPEC = importlib.util.spec_from_file_location("release_notes", SCRIPT)
notes = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(notes)


class ReleaseNotesTests(unittest.TestCase):
    def test_only_the_exact_version_is_extracted_and_markdown_is_preserved(self):
        changelog = "# 更新记录\n\n## 0.1.70\n\n- 不同版本。\n\n## 0.1.7\n\n### 新增\n\n- **系统声音**：不采集麦克风。\n- 工具条提示显示 `3 秒`。\n\n## 0.1.6\n\n- 旧功能。\n"
        self.assertEqual(notes.version_changes(changelog, "0.1.7"),
                         "### 新增\n\n- **系统声音**：不采集麦克风。\n- 工具条提示显示 `3 秒`。\n")

    def test_missing_duplicate_and_empty_records_are_errors(self):
        for changelog in ("## 0.1.6\n\n- 旧功能。\n", "## 0.1.7\n\n### 新增\n", "## 0.1.7\n\n- 功能。\n\n## 0.1.7"):
            with self.subTest(changelog=changelog):
                with self.assertRaisesRegex(ValueError, "0.1.7"):
                    notes.version_changes(changelog, "0.1.7")

    def test_cli_uses_changelog_beside_repository_not_the_callers_directory(self):
        with tempfile.TemporaryDirectory(prefix="clipato-notes-test-") as directory:
            root = Path(directory)
            scripts = root / "scripts"
            scripts.mkdir()
            (scripts / SCRIPT.name).write_bytes(SCRIPT.read_bytes())
            (root / "CHANGELOG.md").write_text("## 0.1.7\n\n- 工具条提示。\n", encoding="utf-8")
            result = subprocess.run([sys.executable, str(scripts / SCRIPT.name), "0.1.7"], cwd=scripts,
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "## 本次更新\n\n- 工具条提示。\n\n")
            missing = subprocess.run([sys.executable, str(scripts / SCRIPT.name), "0.1.8"], cwd=scripts,
                                     capture_output=True, text=True)
            self.assertNotEqual(missing.returncode, 0)
            self.assertEqual(missing.stdout, "")
            self.assertIn("0.1.8", missing.stderr)


if __name__ == "__main__":
    unittest.main()
