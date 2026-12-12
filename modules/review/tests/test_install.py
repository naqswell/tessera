"""Check the standalone CLI installation contract in a disposable home."""
import os
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PATH_BLOCK = b'''# Tessera Review: user commands
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
'''


class ManualInstall(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="tessera install ")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name).resolve()
        self.bin = self.home / ".local/bin"
        self.bin.mkdir(parents=True)
        native = self.bin / "plannotator"
        native.write_text('#!/bin/sh\nif [ "${1-}" = data-dir ]; then printf "%s/native data\\n" "$HOME"; else printf "plannotator 0.29.26\\n"; fi\n')
        native.chmod(0o700)
        self.shell_dir = self.home / "shell settings"
        self.shell_dir.mkdir()
        self.shell = self.shell_dir / ".zshenv"
        self.original = b"# Keep user settings\nexport PERSONAL=kept\n"
        self.shell.write_bytes(self.original)
        self.root = self.home / "checkout"
        for name in ("scripts/install.sh", "scripts/rex-browser.py", "bin/pln"):
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / name, target)
        self.runtime = self.home / "runtime"
        self.runtime.write_text('#!/bin/sh\nprintf \'%s\\n\' \'{"protocol":"tessera-final-feedback","version":1}\'\n')
        self.runtime.chmod(0o700)
        self.env = {**os.environ, "HOME": str(self.home), "ZDOTDIR": str(self.shell_dir),
                    "PATH": "/usr/bin:/bin", "TESSERA_REVIEW_RUNTIME": str(self.runtime),
                    "XDG_CONFIG_HOME": str(self.home / "config"),
                    "XDG_STATE_HOME": str(self.home / "state"),
                    "XDG_DATA_HOME": str(self.home / "data")}

    def run_install(self, *args):
        return subprocess.run(["/bin/sh", str(self.root / "scripts/install.sh"), *args],
                              cwd=self.home, env=self.env, capture_output=True, text=True, timeout=10)

    def test_standalone_repeat_preserves_shell_and_needs_no_editor_or_rex(self):
        first = self.run_install()
        self.assertEqual(first.returncode, 0, first.stderr)
        link = self.bin / "pln"
        self.assertEqual(link.resolve(), self.root / "bin/pln")
        installed = self.shell.read_bytes()
        self.assertTrue(installed.startswith(self.original))
        self.assertEqual(installed.count(b"# Tessera Review: user commands"), 1)
        self.assertEqual(self.run_install().returncode, 0)
        self.assertEqual(self.shell.read_bytes(), installed)
        self.assertFalse((self.home / ".config/nvim").exists())
        self.assertFalse((self.bin / "rex-open").exists())
        native_config = self.home / 'native data/config.json'
        import json
        self.assertIs(json.loads(native_config.read_text())['updateCheck'], False)
        result = subprocess.run([str(link), "--help"], env=self.env,
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Usage: pln", result.stdout)

    def test_invalid_flags_and_missing_rex_fail_before_changes(self):
        for args in [("--invalid",), ("--with-rex", "--invalid"), ("--with-rex",)]:
            result = self.run_install(*args)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertEqual(self.shell.read_bytes(), self.original)
            self.assertFalse((self.bin / "pln").exists())

    def test_existing_update_choice_and_other_settings_are_preserved(self):
        import json
        folder = self.home / 'native data'
        folder.mkdir()
        config = folder / 'config.json'
        original = b'{"theme":"kept","updateCheck":true}\n'
        config.write_bytes(original)
        self.assertEqual(self.run_install().returncode, 0)
        self.assertEqual(config.read_bytes(), original)
        config.write_text('{"theme":"kept"}\n')
        before = config.read_bytes()
        config.chmod(0o640)
        self.assertEqual(self.run_install().returncode, 0)
        self.assertEqual(json.loads(config.read_text()), {'theme': 'kept', 'updateCheck': False})
        self.assertEqual(config.stat().st_mode & 0o777, 0o640)
        self.assertEqual((folder / 'config.json.tessera-review.bak').read_bytes(), before)

    def test_invalid_or_symlink_native_config_is_never_replaced(self):
        folder = self.home / 'native data'
        folder.mkdir()
        config = folder / 'config.json'
        config.write_bytes(b'not json')
        self.assertNotEqual(self.run_install().returncode, 0)
        self.assertEqual(config.read_bytes(), b'not json')
        config.unlink()
        original = self.home / 'managed-config.json'
        original.write_text('{"theme":"kept"}')
        config.symlink_to(original)
        self.assertNotEqual(self.run_install().returncode, 0)
        self.assertTrue(config.is_symlink())
        self.assertEqual(original.read_text(), '{"theme":"kept"}')

    def test_relative_runtime_is_persisted_as_absolute(self):
        self.env["TESSERA_REVIEW_RUNTIME"] = "./runtime"
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(self.bin / "tessera-review"), str(self.runtime.resolve()))
        self.assertTrue((self.bin / "tessera-review").is_file())

    def test_owned_dangling_runtime_link_survives_rebuild(self):
        target = self.root / "target/release/tessera-review"
        target.parent.mkdir(parents=True)
        link = self.bin / "tessera-review"
        destination = os.path.relpath(target, self.bin)
        link.symlink_to(destination)
        fake_bin = self.home / "tools"
        fake_bin.mkdir()
        cargo = fake_bin / "cargo"
        cargo.write_text('#!/bin/sh\nmkdir -p target/release\ncp "$HOME/runtime" target/release/tessera-review\n')
        cargo.chmod(0o700)
        self.env.pop("TESSERA_REVIEW_RUNTIME")
        self.env["PATH"] = str(fake_bin) + ":" + self.env["PATH"]
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(link), destination)
        self.assertTrue(target.is_file())
        self.assertEqual(self.run_install().returncode, 0)

    def test_unrelated_runtime_files_and_links_are_preserved(self):
        link = self.bin / "tessera-review"
        other = self.home / "other"
        for kind in ("file", "dangling", "live"):
            with self.subTest(kind=kind):
                if kind == "file":
                    link.write_text("keep")
                else:
                    if kind == "live":
                        other.write_text("keep")
                    link.symlink_to(other)
                result = self.run_install()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("different tessera-review", result.stderr)
                self.assertEqual(self.shell.read_bytes(), self.original)
                self.assertFalse((self.bin / "pln").exists())
                if kind != "file":
                    self.assertEqual(os.readlink(link), str(other))
                else:
                    self.assertEqual(link.read_text(), "keep")
                link.unlink()

    def test_managed_shell_accepts_only_complete_block_without_writes(self):
        source = self.home / "managed-shell"
        self.shell.unlink()
        self.shell.symlink_to(source)
        for content, succeeds in ((self.original, False), (self.original + PATH_BLOCK, True)):
            source.write_bytes(content)
            source.chmod(0o444)
            result = self.run_install()
            self.assertEqual(result.returncode == 0, succeeds, result.stderr)
            self.assertTrue(self.shell.is_symlink())
            self.assertEqual(source.read_bytes(), content)
            self.assertFalse(Path(str(self.shell) + ".tessera-review.bak").exists())
            source.chmod(0o600)

    def test_damaged_path_blocks_fail_before_install_mutations(self):
        for block in (PATH_BLOCK.splitlines(keepends=True)[0],
                      PATH_BLOCK.replace(b'export PATH=', b'export OTHER='),
                      PATH_BLOCK + PATH_BLOCK):
            with self.subTest(block=block):
                before = self.original + block
                self.shell.write_bytes(before)
                result = self.run_install()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Partial or edited", result.stderr)
                self.assertEqual(self.shell.read_bytes(), before)
                self.assertFalse((self.bin / "pln").exists())
                self.assertFalse((self.home / "native data").exists())
                self.assertFalse(Path(str(self.shell) + ".tessera-review.bak").exists())

    def test_existing_full_block_and_backup_are_preserved(self):
        before = self.original + PATH_BLOCK + b"# Other settings\n"
        self.shell.write_bytes(before)
        backup = Path(str(self.shell) + ".tessera-review.bak")
        backup.write_bytes(b"original backup\n")
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.shell.read_bytes(), before)
        self.assertEqual(backup.read_bytes(), b"original backup\n")
