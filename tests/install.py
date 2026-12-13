"""Exercise actual installs, including a failed replacement and a clean editor."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="Tessera test ") as directory:
    prefix = Path(directory).resolve() / "test installation"
    current = prefix / "current"

    def install(*args, **kwargs):
        return subprocess.run([root / "install.sh", "--prefix", prefix, *args],
                              text=True, **kwargs)

    install("--dry-run", input="4\n\n", check=True)
    assert not prefix.exists()
    install("--profile", "minimal", check=True)
    first = current.resolve()
    assert sorted(p.name for p in (current / "bin").iterdir()) == ["tessera"]
    assert install("--modules", "unknown").returncode != 0
    assert current.resolve() == first
    install("--update", check=True)
    assert current.resolve() != first and (first / "bin/tessera").is_file()
    install("--modules", "jira", check=True)
    assert not (current / "bin/tessera").exists()
    assert not (current / "review").exists()
    env = dict(os.environ, TESSERA_JIRA_SOURCE_ID="demo",
               TESSERA_JIRA_FIXTURE_DIR=str(root / "modules/jira/fixtures/demo"))
    result = subprocess.check_output([current / "bin/tessera-jira-access", "request"],
        input='{"schema_version":1,"operation":"context","key":"DEMO-1"}',
        text=True, env=env)
    assert "DEMO-1" in result
    install("--modules", "agent", check=True)
    assert (current / "bin/tessera-review").exists() and not (current / "review").exists()
    tools = prefix / "fixture"
    tools.mkdir()
    for name in ("rex", "rex-open", "plannotator"):
        fake = tools / name
        fake.write_text('#!/bin/sh\nprintf "%s" "${BROWSER:-}"\n')
        fake.chmod(0o755)
    routed = dict(os.environ, PATH=str(tools) + ":" + os.environ["PATH"],
                  TESSERA_PLANNOTATOR=str(tools / "plannotator"), BROWSER="", PLANNOTATOR_BROWSER="")
    install("--modules", "rex,browser", env=routed, check=True)
    for block, browser, override, expected in [
        ("", "", "", ""), ("fixture", "", "", str(tools / "rex-open")),
        ("fixture", "chosen", "", "chosen"), ("fixture", "", "chosen", ""),
    ]:
        result = subprocess.check_output([current / "bin/pln", "--version"], text=True,
            env=dict(routed, REX_BLOCK=block, BROWSER=browser, PLANNOTATOR_BROWSER=override))
        assert result == expected
    install("--profile", "full", check=True)
    home = prefix / "home"
    home.mkdir()
    env = dict(os.environ, HOME=str(home), NVIM_UI="mobile", XDG_CONFIG_HOME=str(home / "config"),
               XDG_DATA_HOME=str(home / "data"), XDG_STATE_HOME=str(home / "state"),
               XDG_CACHE_HOME=str(home / "cache"))
    subprocess.run([current / "bin/tessera", "--headless", "-i", "NONE", "-c",
        """lua vim.defer_fn(function()
          if vim.v.errmsg ~= '' or vim.fn.exists(':Jira') ~= 2 or
            vim.fn.exists(':ReviewHub') ~= 2 or not package.loaded.tessera_agent then
            vim.cmd('cquit 1')
          end
          vim.cmd('qa!')
        end, 800)"""], cwd=home, env=env, timeout=180, check=True)
    assert not (home / "config/nvim").exists()
    project = home / "example"
    project.mkdir()
    subprocess.run(["git", "init", "-q"], cwd=project, check=True)
    files = [project / "first.txt", project / "second.txt"]
    for path in files:
        path.write_text("before\n")
    subprocess.run(["git", "add", "."], cwd=project, check=True)
    for path in files:
        path.write_text("after\n")
    env["TESSERA_CHANGES_CHECK"] = str(root / "tests/changes.lua")
    subprocess.run([current / "bin/tessera", "--headless", "-i", "NONE", "-c",
                    "lua vim.schedule(function() dofile(vim.env.TESSERA_CHANGES_CHECK) end)"],
                   cwd=project, env=env, timeout=30, check=True)
    env.update(TESSERA_TEST_UI_CORE=str(root / "shared/ui-core"),
               TESSERA_TEST_PRESENTATION=str(root / "shared/nvim-presentation"),
               TESSERA_TEST_HOST_NVIM=str(root / "modules/nvim/nvim/.config/nvim"),
               TESSERA_TEST_NATIVE_PACK=str(home / "data/tessera/site/pack/core/opt"),
               TESSERA_NVIM_REVIEW="none")
    subprocess.run(["nvim", "--headless", "-u", "NONE", "-i", "NONE", "-l",
                    "nvim/tests/check_agent.lua"], cwd=root / "modules/agent", env=env, check=True)
    print("PASS: minimal, update, Jira CLI, Agent without Review UI, full startup, mobile Changes")
