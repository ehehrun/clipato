"""Run the workflow's source validation against real, isolated Git repositories."""

import os
import hashlib
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest


WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/swift.yml"


class ReleaseWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="clipato-workflow-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.git("init", "--quiet", "-b", "main")
        self.git("config", "user.name", "Clipato Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        self.git("config", "tag.gpgsign", "false")
        self.version_file = self.root / "Sources/Clipato/Resources/Version.plist"
        self.version_file.parent.mkdir(parents=True)
        self.write_version("1.2.3", "4")
        (self.root / "scripts").mkdir()
        shutil.copyfile(WORKFLOW.parents[2] / "scripts/release_notes.py", self.root / "scripts/release_notes.py")
        self.changelog = self.root / "CHANGELOG.md"
        self.changelog.write_text("# 更新记录\n\n## 1.2.3\n\n### 新增\n\n- 录制工具栏功能提示。\n\n## 1.2.2\n\n- 上个版本的变化。\n", encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "Release source")
        self.commit = self.git("rev-parse", "HEAD")
        source = WORKFLOW.read_text(encoding="utf-8")
        self.prepare = textwrap.dedent(source.split("python3 - <<'PY'\n", 1)[1].split("\n          PY", 1)[0])

    def git(self, *arguments):
        return subprocess.check_output(
            ["git", *arguments], cwd=self.root, text=True, stderr=subprocess.PIPE,
        ).strip()

    def write_version(self, version, build):
        self.version_file.write_bytes(plistlib.dumps({
            "CFBundleShortVersionString": version, "CFBundleVersion": build,
        }))

    def tag(self, name, annotation=None):
        if annotation is None:
            self.git("tag", name)
        else:
            self.git("tag", "-a", name, "-m", annotation)

    def run_prepare(self, *, tag="", event="push", channel="stable"):
        output = self.root / "outputs"
        output.unlink(missing_ok=True)
        environment = dict(os.environ)
        environment.update({
            "GITHUB_EVENT_NAME": event,
            "GITHUB_REF": f"refs/tags/{tag}" if tag else "refs/heads/main",
            "INPUT_TAG": tag if event == "workflow_dispatch" else "",
            "INPUT_CHANNEL": channel if event == "workflow_dispatch" else "",
            "GITHUB_OUTPUT": str(output),
        })
        result = subprocess.run(
            [sys.executable, "-c", self.prepare], cwd=self.root, env=environment,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        values = dict(line.split("=", 1) for line in output.read_text().splitlines()) if output.exists() else {}
        return result, values

    def assert_valid(self, expected_channel, **arguments):
        result, values = self.run_prepare(**arguments)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(values["sha"], self.commit)
        self.assertEqual(values["version"], "1.2.3")
        self.assertEqual(values["build"], "4")
        self.assertEqual(values["channel"], expected_channel)
        return values

    def test_stable_tag_uses_stable_channel(self):
        self.tag("v1.2.3")
        values = self.assert_valid("stable", tag="v1.2.3")
        self.assertEqual(values["tag"], "v1.2.3")
        self.assertEqual(values["local_release"], "false")

    def test_nightly_tag_uses_nightly_channel_and_build(self):
        self.tag("v1.2.3-nightly.4")
        values = self.assert_valid("nightly", tag="v1.2.3-nightly.4")
        self.assertEqual(values["tag"], "v1.2.3-nightly.4")
        self.assertEqual(values["local_release"], "false")

    def test_tag_version_and_nightly_build_must_match_source(self):
        for tag in ("v1.2.4", "v1.2.4-nightly.4", "v1.2.3-nightly.5"):
            with self.subTest(tag=tag):
                self.tag(tag)
                result, values = self.run_prepare(tag=tag)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("does not match", result.stderr)
                self.assertEqual(values, {})

    def test_other_channels_and_invalid_tag_spellings_are_rejected(self):
        for tag in ("v1.2.3-beta.4", "v1.2.3-test", "v01.2.3", "v1.2.3-nightly.0", "v1.2.3-nightly.04"):
            with self.subTest(tag=tag):
                self.tag(tag)
                result, values = self.run_prepare(tag=tag)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(values, {})

    def test_manual_channel_must_match_tag(self):
        for tag, actual, wrong in (("v1.2.3", "stable", "nightly"), ("v1.2.3-nightly.4", "nightly", "stable")):
            with self.subTest(tag=tag):
                self.tag(tag)
                self.assert_valid(actual, tag=tag, event="workflow_dispatch", channel=actual)
                result, values = self.run_prepare(tag=tag, event="workflow_dispatch", channel=wrong)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(values, {})

    def test_manual_empty_tag_preserves_selected_channel_and_artifact_only_mode(self):
        for channel in ("stable", "nightly"):
            with self.subTest(channel=channel):
                values = self.assert_valid(channel, event="workflow_dispatch", channel=channel)
                self.assertEqual(values["tag"], "")
                self.assertEqual(values["local_release"], "false")

    def test_exact_local_build_marker_skips_push_builds_for_both_channels(self):
        for tag, channel in (("v1.2.3", "stable"), ("v1.2.3-nightly.4", "nightly")):
            with self.subTest(tag=tag):
                self.tag(tag, f"Clipato local release\n\nClipato-Local-Build: {self.commit}")
                values = self.assert_valid(channel, tag=tag)
                self.assertEqual(values["local_release"], "true")
                manual = self.assert_valid(channel, tag=tag, event="workflow_dispatch", channel=channel)
                self.assertEqual(manual["local_release"], "false")

    def test_local_marker_requires_exact_sha_and_complete_annotation_line(self):
        annotations = (
            f"Clipato-Local-Build: {'0' * 40}",
            f"Prefix Clipato-Local-Build: {self.commit}",
            f"Clipato-Local-Build: {self.commit} suffix",
        )
        for annotation in annotations:
            with self.subTest(annotation=annotation):
                self.tag("v1.2.3-nightly.4", f"Clipato\n\n{annotation}")
                values = self.assert_valid("nightly", tag="v1.2.3-nightly.4")
                self.assertEqual(values["local_release"], "false")
                self.git("tag", "--delete", "v1.2.3-nightly.4")

    def test_tag_metadata_is_read_from_tagged_commit_instead_of_current_head(self):
        self.tag("v1.2.3-nightly.4")
        self.write_version("2.0.0", "5")
        self.changelog.write_text("## 2.0.0\n\n- 后续版本的功能。\n", encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "Later version")
        values = self.assert_valid("nightly", tag="v1.2.3-nightly.4")
        self.assertEqual(values["sha"], self.commit)

    def test_release_rejects_missing_empty_or_duplicate_version_changes_before_build(self):
        for content in ("## 1.2.2\n\n- 旧功能。\n", "## 1.2.3\n\n### 新增\n", "## 1.2.3\n\n- 一个功能。\n\n## 1.2.3\n\n- 重复版本。\n"):
            with self.subTest(content=content):
                self.changelog.write_text(content, encoding="utf-8")
                self.git("add", ".")
                self.git("commit", "--quiet", "-m", "Invalid version changes")
                self.tag("v1.2.3")
                result, values = self.run_prepare(tag="v1.2.3")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("CHANGELOG.md", result.stderr)
                self.assertIn("1.2.3", result.stderr)
                self.assertEqual(values, {})
                self.git("tag", "--delete", "v1.2.3")

    def test_later_head_notes_cannot_repair_missing_changes_in_the_release_tag(self):
        self.changelog.write_text("## 1.2.2\n\n- 旧功能。\n", encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "Release without current changes")
        self.tag("v1.2.3")
        self.changelog.write_text("## 1.2.3\n\n- 后补功能记录。\n", encoding="utf-8")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "Later changelog")
        result, values = self.run_prepare(tag="v1.2.3")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CHANGELOG.md", result.stderr)
        self.assertEqual(values, {})

    def test_artifact_only_build_does_not_require_release_changes(self):
        self.changelog.unlink()
        self.git("add", "--all")
        self.git("commit", "--quiet", "-m", "Build without release changes")
        self.commit = self.git("rev-parse", "HEAD")
        self.assert_valid("stable", event="workflow_dispatch")

    def release_fixture(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        step = source.split("      - name: Verify assets and publish Release\n", 1)[1]
        script, separator, _ = textwrap.dedent(step.split("        run: |\n", 1)[1]).partition("\ngh release create ")
        self.assertTrue(separator, "The fixture must stop before the real publish command.")
        script += '\nprintf \'%s\\n\' "${assets[@]}"\n'
        assets = self.root / "release-assets"
        assets.mkdir()
        for architecture in ("arm64", "x86_64", "universal"):
            image = assets / f"Clipato-1.2.3-4-{architecture}.dmg"
            image.write_bytes(architecture.encode("ascii"))
            digest = hashlib.sha256(image.read_bytes()).hexdigest()
            image.with_suffix(".dmg.sha256").write_text(f"{digest}  {image.name}\n", encoding="utf-8")
        binary = self.root / "bin"
        binary.mkdir()
        checksum = binary / "sha256sum"
        checksum.write_text(
            f"#!{sys.executable}\n"
            "import hashlib, pathlib, sys\n"
            "expected, name = pathlib.Path(sys.argv[2]).read_text().strip().split('  ', 1)\n"
            "sys.exit(0 if hashlib.sha256(pathlib.Path(name).read_bytes()).hexdigest() == expected else 1)\n",
            encoding="utf-8",
        )
        checksum.chmod(0o755)
        environment = dict(os.environ, VERSION="1.2.3", BUILD="4", RUNNER_TEMP=str(self.root),
                           PATH=str(binary) + os.pathsep + os.environ["PATH"])
        return assets, script, environment

    def test_release_body_contains_version_changes_before_existing_installation_notes(self):
        assets, script, environment = self.release_fixture()
        for channel in ("stable", "nightly"):
            with self.subTest(channel=channel):
                result = subprocess.run(["bash", "-e", "-c", script], cwd=assets, env=dict(environment, CHANNEL=channel),
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                expected_assets = [
                    f"Clipato-1.2.3-4-{architecture}{extension}"
                    for architecture in ("arm64", "x86_64", "universal")
                    for extension in (".dmg", ".dmg.sha256")
                ]
                self.assertEqual(result.stdout.splitlines(), expected_assets)
                body = (self.root / "release-notes.md").read_text(encoding="utf-8")
                self.assertTrue(body.startswith("## 本次更新\n"))
                self.assertIn("录制工具栏功能提示。", body)
                self.assertNotIn("上个版本的变化", body)
                self.assertLess(body.index("## 本次更新"), body.index("## 下载"))
                self.assertIn(f"渠道：{channel.title()}", body)
                self.assertIn("## 安装说明", body)
                for architecture in ("arm64", "x86_64", "universal"):
                    self.assertIn(f"-{architecture}.dmg", body)
                self.assertIn("Apple Silicon", body)
                self.assertIn("Intel", body)

    def test_release_rejects_a_missing_image_or_checksum_for_every_architecture(self):
        assets, script, environment = self.release_fixture()
        for architecture in ("arm64", "x86_64", "universal"):
            for extension in (".dmg", ".dmg.sha256"):
                with self.subTest(architecture=architecture, extension=extension):
                    path = assets / f"Clipato-1.2.3-4-{architecture}{extension}"
                    original = path.read_bytes()
                    path.unlink()
                    try:
                        result = subprocess.run(["bash", "-e", "-c", script], cwd=assets,
                                                env=dict(environment, CHANNEL="stable"), capture_output=True, text=True)
                        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                        self.assertFalse((self.root / "release-notes.md").exists())
                    finally:
                        path.write_bytes(original)

    def test_release_rejects_a_changed_image_for_every_architecture(self):
        assets, script, environment = self.release_fixture()
        for architecture in ("arm64", "x86_64", "universal"):
            with self.subTest(architecture=architecture):
                path = assets / f"Clipato-1.2.3-4-{architecture}.dmg"
                original = path.read_bytes()
                path.write_bytes(original + b"changed after checksum")
                try:
                    result = subprocess.run(["bash", "-e", "-c", script], cwd=assets,
                                            env=dict(environment, CHANNEL="nightly"), capture_output=True, text=True)
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertFalse((self.root / "release-notes.md").exists())
                finally:
                    path.write_bytes(original)

    def test_build_matrix_keeps_all_three_artifacts_and_runs_tests_on_both_native_architectures(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        build = source.split("  build:\n", 1)[1].split("\n  release:", 1)[0]
        matrix = build.split("matrix:\n", 1)[1].split("    env:\n", 1)[0]
        entries = re.findall(r"- arch: (\S+)\s+runner: (\S+)\s+host_arch: (\S+)", matrix)
        self.assertEqual(entries, [
            ("arm64", "macos-15", "arm64"),
            ("x86_64", "macos-15-intel", "x86_64"),
            ("universal", "macos-15", "arm64"),
        ])
        self.assertIn("runs-on: ${{ matrix.runner }}", build)
        host_binding = re.search(r"(?m)^\s+([A-Z][A-Z0-9_]*): \$\{\{ matrix\.host_arch \}\}$", build)
        self.assertIsNotNone(host_binding)
        self.assertIn(f'test "$(uname -m)" = "${host_binding.group(1)}"', build)
        self.assertRegex(build, r"if:\s*(?:\$\{\{\s*)?matrix\.arch\s*!=\s*['\"]universal['\"]")
        self.assertIn('ARCH: ${{ matrix.arch }}', build)
        self.assertIn('./scripts/build-dmg.sh --arch "$ARCH" --channel adhoc', build)
        self.assertIn('name: clipato-dmg-${{ matrix.arch }}', build)
        release = source.split("\n  release:", 1)[1]
        self.assertIn("pattern: clipato-dmg-*", release)
        self.assertIn("merge-multiple: true", release)

    def test_only_version_tags_and_manual_runs_can_trigger_the_workflow(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        triggers = source.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertRegex(triggers, r"push:\s+tags:\s*\['v\*'\]")
        self.assertIn("workflow_dispatch:", triggers)
        self.assertNotRegex(triggers, r"(?m)^\s*(pull_request|schedule|branches):")


if __name__ == "__main__":
    unittest.main()
