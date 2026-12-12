"""Build an independent Tessera installation and switch it into use atomically."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROFILES = dict(minimal="nvim", default="nvim,review,agent", full="nvim,review,agent,jira")
CHOICES = ("nvim", "review", "agent", "jira", "rex", "browser")


def select(parser, args, active):
    interactive = not (args.update or args.profile or args.modules is not None)
    if args.update:
        if not active.exists():
            parser.error("No previous selection at this prefix")
        chosen = set(json.loads((active / "selection.json").read_text()))
    elif interactive:
        chosen = set(PROFILES["default"].split(","))
        if active.exists():
            chosen = set(json.loads((active / "selection.json").read_text()))
        while True:
            print("\nTessera — toggle a number, Enter to preview, q to quit")
            for i, name in enumerate(CHOICES, 1):
                print(f"{i} [{'x' if name in chosen else ' '}] {name}")
            key = input("> ").strip()
            if key == "q":
                raise SystemExit()
            if not key:
                break
            if key in map(str, range(1, len(CHOICES) + 1)):
                chosen ^= {CHOICES[int(key) - 1]}
    else:
        chosen = set((PROFILES[args.profile] if args.profile else args.modules).split(","))
    if not chosen or chosen.difference(CHOICES):
        parser.error("Select one or more of: " + ", ".join(CHOICES))
    resolved = chosen.copy()
    if chosen & {"agent", "rex"}:
        resolved.add("nvim")
    if "browser" in chosen:
        resolved.add("review")
    if resolved & {"agent", "review"}:
        resolved.add("review-runtime")
    if "nvim" in resolved:
        resolved.update(("ui-core", "presentation"))
    print("Selected:", ", ".join(sorted(chosen)))
    print("Dependencies:", ", ".join(sorted(resolved - chosen)) or "none")
    print("Destination:", active)
    if interactive and not args.dry_run and input("Install? [y/N] ").lower() != "y":
        raise SystemExit()
    return chosen, resolved


def build(enabled, dest):
    commands = dest / "bin"
    commands.mkdir()
    modules = ROOT / "modules"

    def rust(directory, name):
        target = directory / "target"
        subprocess.run(["cargo", "build", "--locked", "--release", "--target-dir", target],
                       cwd=directory, check=True)
        shutil.copy2(target / "release" / name, commands / name)

    if "review-runtime" in enabled:
        rust(modules / "review", "tessera-review")
        shutil.copy2(modules / "review/bin/pln", commands / "pln")
    if "jira" in enabled:
        for part in ("access", "handoff"):
            rust(modules / "jira" / part, "tessera-jira-" + part)
    if "rex" in enabled:
        shutil.copy2(modules / "nvim/rex/.config/rex/init.lua", dest / "rex.lua")
    if "nvim" not in enabled:
        return
    config = dest / "config/tessera"
    shutil.copytree(modules / "nvim/nvim/.config/nvim", config,
                    ignore=shutil.ignore_patterns("tests", "__pycache__"))
    (config / "init.lua").rename(config / "host.lua")
    shutil.copy2(ROOT / "scripts/init.lua", config / "init.lua")
    for name in ("ui-core", "nvim-presentation"):
        shutil.copytree(ROOT / "shared" / name / "lua", dest / name / "lua")
    for name in ("agent", "jira", "review"):
        if name in enabled:
            shutil.copytree(modules / name / "nvim/lua", dest / name / "lua")
            plugin = modules / name / "nvim/plugin"
            if plugin.exists():
                shutil.copytree(plugin, dest / name / "plugin")
    launcher = commands / "tessera"
    launcher.write_text(f"""#!/bin/sh
set -eu
export TESSERA_BUNDLE={shlex.quote(str(dest))}
export PATH="$TESSERA_BUNDLE/bin:$PATH"
export TESSERA_USER_CONFIG="${{XDG_CONFIG_HOME:-$HOME/.config}}/tessera/local.lua"
export TESSERA_NVIM_REVIEW={'plannotator' if 'browser' in enabled else 'none'}
export NVIM_APPNAME=tessera XDG_CONFIG_HOME="$TESSERA_BUNDLE/config"
exec nvim "$@"
""")
    launcher.chmod(0o755)


def main():
    parser = argparse.ArgumentParser(description=__doc__, prog="./install.sh")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--profile", choices=PROFILES)
    group.add_argument("--modules", help="comma-separated: " + ",".join(CHOICES))
    group.add_argument("--update", action="store_true", help="rebuild previous selection")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--prefix", type=Path, default=Path.home() / ".local/opt/tessera")
    args = parser.parse_args()
    prefix = args.prefix.expanduser().resolve()
    active = prefix / "current"
    if os.path.lexists(active) and not (active.is_symlink() and
            active.resolve().parent == prefix and (active / "selection.json").is_file()):
        parser.error(f"Unmanaged destination: {active}")
    chosen, enabled = select(parser, args, active)
    if args.dry_run:
        return
    for feature, tool in [("nvim", "nvim"), ("nvim", "git"), ("review-runtime", "cargo"),
                          ("jira", "cargo"), ("browser", "plannotator"), ("rex", "rex")]:
        if feature in enabled and not shutil.which(tool):
            parser.error(f"Install {tool} first or adjust PATH")
    prefix.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(prefix="build-", dir=prefix))
    try:
        build(enabled, dest)
        (dest / "selection.json").write_text(json.dumps(sorted(chosen)) + "\n")
        link = dest / ".activate"
        link.symlink_to(dest)
        link.replace(active)
    except Exception:
        shutil.rmtree(dest)
        raise
    print("Installed:", dest)
    print("export PATH=" + shlex.quote(str(active / "bin")) + ':$PATH')
    if "rex" in enabled:
        print("Load the shortcuts from Rex init.lua: dofile(" + json.dumps(str(active / "rex.lua")) + ")")


if __name__ == "__main__":
    main()
