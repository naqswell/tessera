import hashlib
import os
from pathlib import Path
import shutil
import shlex
import subprocess
import sys
import tarfile
import tempfile

repo = Path(__file__).resolve().parents[4]
config = repo / 'nvim/.config/nvim'
lock = config / 'nvim-pack-lock.json'
original_lock = hashlib.sha256(lock.read_bytes()).digest()

with tempfile.TemporaryDirectory(prefix='nvim-portable-') as directory:
    root = Path(directory)
    checkout = root / 'checkout with spaces'
    bundle = root / 'tessera-nvim.tar.gz'
    subprocess.run([sys.executable, str(repo / 'scripts/export-nvim'), str(bundle)], check=True, capture_output=True)
    with tarfile.open(bundle) as archive:
        names = archive.getnames()
        assert 'tessera-nvim/scripts/install.sh' in names
        assert 'tessera-nvim/docs/install-together.md' in names
        assert 'tessera-nvim/nvim/.config/nvim/lua/browser_review.lua' in names
        assert not any(name.endswith(('browser_diff.lua', 'check_difit.lua')) for name in names)
        assert all(not any(part in {'.git', '.env', '.codex', '.claude'} for part in Path(name).parts) for name in names)
        archive.extractall(root)
    (root / 'tessera-nvim').rename(checkout)
    (checkout / 'rex/.config/rex').mkdir(parents=True, exist_ok=True)
    (checkout / 'rex/.config/rex/init.lua').write_text('return {}\n')
    binaries = root / 'bin'
    binaries.mkdir()
    nvim = shlex.quote(shutil.which('nvim'))
    for name, body in {
        'brew': 'case "$1" in shellenv) exit 0;; --prefix) printf /unused-prefix;; bundle) exit "${NVIM_TEST_BREW_EXIT:-0}";; *) exit 2;; esac',
        'rex': 'printf "%s\\n" "$*" >> "$NVIM_TEST_REX_LOG"',
        'pln': 'exit 0',
        'npm': 'printf "%s\\n" "$*" >> "$NVIM_TEST_NPM_LOG"',
        'nvim': 'if [ "${NVIM_TEST_NVIM_FAIL:-0}" = 1 ]; then printf \'{"plugins":[]}\\n\' > "$XDG_CONFIG_HOME/nvim/nvim-pack-lock.json"; exit 23; fi\nexec ' + nvim + ' "$@"',
    }.items():
        tool = binaries / name
        tool.write_text('#!/bin/sh\n' + body + '\n')
        tool.chmod(0o755)
    target = root / 'config'
    (target / 'nvim').mkdir(parents=True)
    (target / 'nvim/init.lua').write_text('previous Neovim config\n')
    (target / 'rex').mkdir()
    (target / 'rex/init.lua').write_text('previous Rex config\n')
    env = dict(os.environ, PATH=str(binaries) + os.pathsep + os.environ['PATH'],
               XDG_CONFIG_HOME=str(target), XDG_STATE_HOME=str(root / 'state'),
               XDG_CACHE_HOME=str(root / 'cache'), NVIM_TEST_REX_LOG=str(root / 'rex.log'),
               NVIM_TEST_NPM_LOG=str(root / 'npm.log'))
    if os.environ.get('NVIM_PORTABLE_COLD') == '1':
        env['XDG_DATA_HOME'] = str(root / 'data')
    def install(*args, expected=0, **overrides):
        result = subprocess.run(['sh', str(checkout / 'scripts/install.sh'), *args],
                                env=dict(env, **overrides), capture_output=True, text=True, timeout=360)
        assert result.returncode == expected, result.stdout + result.stderr

    install('--with-rex', expected=1, NVIM_TEST_BREW_EXIT='1')
    assert (target / 'nvim/init.lua').read_text() == 'previous Neovim config\n'
    assert not list(target.glob('nvim.backup-*'))
    obsolete = checkout / 'nvim/.config/nvim/lua/obsolete-review.lua'
    obsolete.write_text('return {}\n')
    install('--with-rex')
    assert (target / 'nvim/lua/obsolete-review.lua').is_symlink()
    obsolete.unlink()
    (target / 'nvim/personal-note.txt').write_text('Keep this user file\n')
    backups = list(target.glob('nvim.backup-*'))
    assert len(backups) == 1 and (backups[0] / 'init.lua').read_text() == 'previous Neovim config\n'
    rex_backups = list(target.glob('rex.backup-*'))
    assert len(rex_backups) == 1 and (rex_backups[0] / 'init.lua').read_text() == 'previous Rex config\n'
    assert (target / 'nvim/init.lua').samefile(checkout / 'nvim/.config/nvim/init.lua')
    install('--with-rex')
    assert not (target / 'nvim/lua/obsolete-review.lua').is_symlink(), 'upgrade kept an obsolete owned link'
    assert (target / 'nvim/personal-note.txt').read_text() == 'Keep this user file\n'
    assert list(target.glob('nvim.backup-*')) == backups, 'repeat install backed up its own config'
    assert list(target.glob('rex.backup-*')) == rex_backups
    assert (root / 'rex.log').read_text().splitlines() == ['config reload', 'config reload']
    assert (target / 'tessera/nvim-review').read_text() == 'none\n'
    assert not (root / 'npm.log').exists(), 'default install included an optional review provider'
    install('--browser-review', 'plannotator')
    assert (target / 'tessera/nvim-review').read_text() == 'plannotator\n'
    install()
    assert (target / 'tessera/nvim-review').read_text() == 'plannotator\n', 'repeat install forgot provider'
    install('--browser-review', 'invalid', expected=1)
    install('--browser-review', 'difit', expected=1)
    (target / 'tessera/nvim-review').write_text('difit\n')
    install(expected=1)
    assert (target / 'tessera/nvim-review').read_text() == 'difit\n', 'legacy setting overwritten without a selected replacement'
    install('--browser-review', 'plannotator')
    assert not (root / 'npm.log').exists(), 'review selection installed an obsolete npm tool'
    bad = root / 'bad-config/tessera'
    bad.mkdir(parents=True)
    (bad / 'nvim-review').mkdir()
    install('--browser-review', 'none', expected=1, XDG_CONFIG_HOME=str(bad.parent))
    assert not (bad.parent / 'nvim').exists(), 'invalid settings type was checked after changing editor config'

    install('--with-rex', '--browser-review', 'none', expected=23, NVIM_TEST_NVIM_FAIL='1')
    assert (target / 'tessera/nvim-review').read_text() == 'plannotator\n', 'failed install changed provider'
    assert hashlib.sha256((checkout / 'nvim/.config/nvim/nvim-pack-lock.json').read_bytes()).digest() == original_lock
    linked = root / 'linked'
    linked.mkdir()
    (linked / 'nvim').symlink_to(checkout / 'nvim/.config/nvim', target_is_directory=True)
    install(XDG_CONFIG_HOME=str(linked))
    assert (linked / 'nvim').is_symlink() and not list(linked.glob('nvim.backup-*'))
    assert hashlib.sha256(lock.read_bytes()).digest() == original_lock, 'installation changed plugin revisions'
    assert hashlib.sha256((checkout / 'nvim/.config/nvim/nvim-pack-lock.json').read_bytes()).digest() == original_lock
    review_source = os.environ.get('TESSERA_REVIEW_CHECKOUT')
    if review_source:
        source = Path(review_source).expanduser().resolve()
        assert (source / 'docs/install-together.md').read_bytes() == (checkout / 'docs/install-together.md').read_bytes(), 'module installation guides diverged'
        review = root / 'review checkout with spaces'
        for relative in ('scripts/install.sh', 'scripts/rex-browser.py', 'bin/pln'):
            destination = review / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / relative, destination)
        # A fresh parent shell cannot see pln yet. No global fixture command may hide that gap.
        (binaries / 'pln').unlink()
        original_home = Path.home()
        clean_path = os.pathsep.join(part for part in env['PATH'].split(os.pathsep)
                                    if Path(part).resolve() != (original_home / '.local/bin').resolve())
        home = root / 'combined home'
        user_bin = home / '.local/bin'
        user_bin.mkdir(parents=True)
        native = user_bin / 'plannotator'
        native.write_text('#!/bin/sh\nif [ "${1-}" = data-dir ]; then printf "%s/native data\\n" "$HOME"; else printf "plannotator 0.29.25\\n"; fi\n')
        native.chmod(0o700)
        pair = dict(env, TESSERA_REVIEW_RUNTIME=str(source / 'target/debug/tessera-review'), HOME=str(home), ZDOTDIR=str(home / 'zsh'), PATH=clean_path,
                    XDG_CONFIG_HOME=str(home / 'config'), XDG_STATE_HOME=str(home / 'state'),
                    XDG_CACHE_HOME=str(home / 'cache'),
                    XDG_DATA_HOME=env.get('XDG_DATA_HOME', str(original_home / '.local/share')))

        def composed(*args, expected=0, **overrides):
            result = subprocess.run(['sh', str(checkout / 'scripts/install.sh'), *args],
                                    env=dict(pair, **overrides), capture_output=True, text=True, timeout=360)
            assert result.returncode == expected, result.stdout + result.stderr

        composed('--browser-review', 'none')
        assert not (user_bin / 'pln').exists(), 'standalone editor installed another module'
        settings = home / 'config/tessera/nvim-review'
        editor_before = (home / 'config/nvim/init.lua').read_bytes()
        result = subprocess.run(['sh', str(review / 'scripts/install.sh')], env=pair,
                                capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, result.stdout + result.stderr
        assert settings.read_text() == 'none\n', 'standalone review changed editor selection'
        assert (home / 'config/nvim/init.lua').read_bytes() == editor_before
        assert (user_bin / 'pln').samefile(review / 'bin/pln')
        assert not (user_bin / 'rex-open').exists(), 'default review setup selected Rex'
        composed('--with-review', str(review))
        assert settings.read_text() == 'plannotator\n', 'combined setup did not select review'
        shell = home / 'zsh/.zshenv'
        without_rex = shell.read_bytes()
        assert b'rex-browser' not in without_rex
        composed('--with-review', str(review))
        assert shell.read_bytes() == without_rex, 'repeat setup duplicated PATH'
        composed('--with-review', str(review), '--with-rex')
        with_rex = shell.read_bytes()
        assert with_rex.count(b'# >>> tessera-review rex-browser >>>') == 1
        assert (user_bin / 'rex-open').is_symlink()
        assert (home / 'config/rex/init.lua').samefile(checkout / 'rex/.config/rex/init.lua')
        composed('--with-review', str(review), '--with-rex')
        assert shell.read_bytes() == with_rex
        composed('--with-review', str(review), '--browser-review', 'none', expected=1)
        composed('--with-review', str(root / 'missing checkout'), expected=1)
        composed('--with-review', str(review), expected=23, NVIM_TEST_NVIM_FAIL='1')
        assert settings.read_text() == 'plannotator\n', 'editor failure overwrote saved selection'
        assert shell.read_bytes() == with_rex, 'editor failure rolled back an independent installed module'
        assert (user_bin / 'pln').samefile(review / 'bin/pln')
        assert hashlib.sha256((checkout / 'nvim/.config/nvim/nvim-pack-lock.json').read_bytes()).digest() == original_lock
        print('PASS: independent editor/review, composed setup without parent PATH reload, optional Rex in both modules, repeats, conflicts and failure preservation')
print('PASS: standalone archive install without Git checkout, configs preserved, repeat install, XDG paths, spaces, optional Rex and review providers, saved selection, invalid settings refused, obsolete provider rejected, lock restored after failure')
