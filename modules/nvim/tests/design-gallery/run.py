#!/usr/bin/env python3
"""Opt-in offline fixture launcher. No installation or asset discovery."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import hashlib
import signal

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def fingerprint(path):
    return {str(p.relative_to(path)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(path.rglob("*")) if p.is_file() and ".git" not in p.parts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--launch", action="store_true")
    parser.add_argument("--target-contract", action="store_true",
                        help="fail on unmet design contracts; does not certify unbound components")
    parser.add_argument("--output", type=Path, required=True,
                        help="new directory for synthetic observations")
    args = parser.parse_args()
    if args.launch and args.target_contract:
        parser.error("--target-contract is a bounded matrix mode, not an interactive launch")
    assets = os.environ.get("TESSERA_GALLERY_PACK")
    if not assets or not Path(assets).is_dir():
        parser.error("set TESSERA_GALLERY_PACK to existing site/pack/core/opt assets")
    nvim = shutil.which("nvim")
    if not nvim:
        parser.error("existing Neovim required")
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="tessera-gallery-") as temporary:
        box = Path(temporary)
        for name in ("config", "data", "state", "cache", "home", "work", "empty-bin"):
            (box / name).mkdir()
        copied, sources = {}, {"host": ROOT / "nvim/.config/nvim",
                               "harness": HERE, "assets": Path(assets)}
        shutil.copytree(ROOT / "nvim/.config/nvim", box / "config/nvim",
                        ignore=shutil.ignore_patterns(".git"))
        copied["host"] = fingerprint(box / "config/nvim")
        (args.output / "host-fingerprints.json").write_text(
            json.dumps(copied["host"], indent=2) + "\n")
        shutil.copytree(HERE, box / "harness", ignore=shutil.ignore_patterns("__pycache__"))
        copied["harness"] = fingerprint(box / "harness")
        shutil.copytree(assets, box / "data/nvim/site/pack/core/opt",
                        ignore=shutil.ignore_patterns(".git"))
        copied["assets"] = fingerprint(box / "data/nvim/site/pack/core/opt")
        for name in ("harness", "assets"):
            (args.output / (name + "-fingerprints.json")).write_text(
                json.dumps(copied[name], indent=2) + "\n")
        # Allowlisted environment: no inherited provider/agent/native state paths.
        env = {k: os.environ[k] for k in ("TERM", "COLORTERM", "LANG", "LC_ALL")
               if k in os.environ}
        env.update(HOME=str(box / "home"), PATH=str(box / "empty-bin"),
                   XDG_CONFIG_HOME=str(box / "config"), XDG_DATA_HOME=str(box / "data"),
                   XDG_STATE_HOME=str(box / "state"), XDG_CACHE_HOME=str(box / "cache"),
                   TESSERA_GALLERY_HARNESS=str(box / "harness"), TESSERA_GALLERY_OUTPUT=str(args.output),
                   TESSERA_GALLERY_TARGET_CONTRACT="1" if args.target_contract else "0",
                   TESSERA_GALLERY_LAUNCH="1" if args.launch else "0")
        modules = {}
        for name in ("JIRA", "REVIEW", "UI_CORE", "PRESENTATION"):
            selected = os.environ.get("TESSERA_GALLERY_" + name)
            if selected:
                source = Path(selected) / "nvim"
                if name in ("UI_CORE", "PRESENTATION"):
                    source = Path(selected)
                if not source.is_dir():
                    parser.error("selected plugin checkout must contain nvim/: " + name)
                source = source.resolve()
                sources[name.lower()] = source
                shutil.copytree(source, box / name.lower(),
                                ignore=shutil.ignore_patterns(".git"))
                copied[name.lower()] = fingerprint(box / name.lower())
                env["TESSERA_GALLERY_" + name] = str(box / name.lower())
                (args.output / (name.lower() + "-fingerprints.json")).write_text(
                    json.dumps(copied[name.lower()], indent=2) + "\n")
                if name == "PRESENTATION":
                    # panel_test_init.lua consumes this explicit selection and
                    # sets vim.g.tessera_host_options.presentation={enabled=true}
                    # before the fixture loads the real host adapter.
                    env["TESSERA_TEST_PRESENTATION"] = str(box / "presentation")
                    modules[name] = "copied explicit API 1 kit; host option enabled at fixture bootstrap"
                elif name == "UI_CORE":
                    modules[name] = "copied explicit dependency"
                elif name == "REVIEW":
                    modules[name] = "selected real panel fixture; see summary"
                else:
                    modules[name] = ("SKIP composition: copied explicit checkout; "
                                     "no certified offline adapter fixture")
            else:
                modules[name] = "SKIP: explicit checkout not selected"
        (args.output / "environment.json").write_text(json.dumps({
            "modules": modules, "terminal": env.get("TERM"),
            "colorterm": env.get("COLORTERM"), "palette": "unknown terminal RGB defaults",
            "assets": sorted(p.name for p in (box / "data/nvim/site/pack/core/opt").iterdir() if p.is_dir()),
            "nvim_version": subprocess.run([nvim, "--version"], env=env, cwd=box / "work",
                                           check=True, capture_output=True, text=True,
                                           timeout=5).stdout,
            "scope": "offline gallery, not runtime parity or physical touch evidence",
            "target_contract": args.target_contract,
        }, indent=2) + "\n")
        command = [nvim, "-i", "NONE", "-u", str(box / "harness/init.lua")]
        if not args.launch:
            command = [nvim, "--headless", "-u", "NONE", "-i", "NONE",
                       "-l", str(box / "harness/matrix.lua")]
        process = subprocess.Popen(command, cwd=box / "work", env=env,
                                   start_new_session=not args.launch)
        try:
            status = process.wait(timeout=None if args.launch else 60)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            if args.launch:
                process.terminate()
            else:
                os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                if args.launch:
                    process.kill()
                else:
                    os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            print("FAIL: bounded matrix timeout/interruption; child group stopped")
            status = 1
        # Prove the observed copies still match the selected source trees after
        # the run; a concurrent source edit is visible rather than hidden.
        stability = {}
        for name, source in sources.items():
            live = fingerprint(source) if source.is_dir() else {}
            if name == "harness":
                live = {k: v for k, v in live.items() if "__pycache__" not in k}
            expected = copied.get(name, {})
            missing = sorted(set(expected) - set(live))
            extra = sorted(set(live) - set(expected))
            changed = sorted(k for k in expected
                             if k in live and expected[k] != live[k])
            stability[name] = {"files": len(expected),
                               "stable": not (missing or extra or changed),
                               "missing": missing, "extra": extra, "changed": changed}
        (args.output / "source-stability.json").write_text(
            json.dumps(stability, indent=2) + "\n")
        return status


if __name__ == "__main__":
    raise SystemExit(main())
