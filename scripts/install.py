"""Build an independent Tessera installation and switch it into use atomically."""
import argparse
import json
import os
import re
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROFILES = dict(minimal="nvim", default="nvim,review,agent", full="nvim,review,agent,jira")
CHOICES = ("nvim", "review", "agent", "jira", "rex", "browser")


def builds(prefix):
    for path in sorted(prefix.glob("build-*")):
        if not path.is_symlink() and (path / "selection.json").is_file():
            yield path


def activate(dest, active):
    temp = tempfile.mkdtemp(dir=dest.parent)
    try:
        link = Path(temp) / "activate"
        link.symlink_to(dest)
        link.replace(active)
    finally:
        shutil.rmtree(temp, ignore_errors=True)


def doctor(dest):
    selected = set(json.loads((dest / "selection.json").read_text()))
    print("Build:", dest)
    print("Modules:", ", ".join(sorted(selected)))
    required = ["git"]
    if selected & {"nvim", "agent", "rex"}:
        required += ["nvim", "bin/tessera", "manage.py", "config/tessera/init.lua", "config/tessera/host.lua",
                     "ui-core/lua/tessera_ui_core/init.lua",
                     "nvim-presentation/lua/tessera_nvim_presentation/init.lua"]
        for module in ("agent", "review", "jira"):
            if module in selected or (module == "review" and "browser" in selected):
                required.append(f"{module}/lua/tessera_{module}/init.lua")
    if selected & {"agent", "review", "browser"}:
        required += ["bin/pln", "bin/tessera-review"]
    if "jira" in selected:
        required += ["bin/tessera-jira-access", "bin/tessera-jira-handoff"]
    if "browser" in selected:
        required.append("plannotator")
    if "rex" in selected:
        required += ["rex", "rex.lua"]
        if "browser" in selected:
            required.append("./pln-native")
    missing = []
    for name in required:
        path = dest / name
        if name.endswith((".lua", ".py")):
            ok = path.is_file() and os.access(path, os.R_OK)
        elif "/" in name:
            ok = path.is_file() and os.access(path, os.X_OK)
        else:
            ok = shutil.which(name)
        print("OK" if ok else "Missing", name)
        if not ok:
            missing.append(name)
    print("GitHub CLI (optional):", shutil.which("gh") or "missing")
    print("Rex terminal:", "yes" if os.getenv("REX_BLOCK") else "no")
    raise SystemExit(int(bool(missing)))


def return_to_editor():
    block = os.getenv("REX_BLOCK", "")
    editor = os.getenv("TESSERA_REX_EDITOR", "")
    pattern = r"block:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}"
    if not Path(__file__).with_name("rex.lua").is_file() or not all(
            re.fullmatch(pattern, value) for value in (block, editor)):
        raise SystemExit("No linked Rex editor. Use the tab picker or 'tessera -- editor' to edit a file.")
    executable = shutil.which("rex")
    if not executable:
        raise SystemExit("Rex CLI unavailable. Use the Rex tab picker.")
    os.execv(executable, [executable, "--autostart=false", "focus", "-s", block, editor])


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
        if "browser" in enabled:
            # Scope routing to this build's pln, not all processes started by Neovim.
            alias = shutil.which("rex-open")
            if not alias:
                alias = dest / "rex-open"
                alias.symlink_to(Path(shutil.which("rex")).absolute())
            pln = commands / "pln"
            pln.rename(dest / "pln-native")
            pln.write_text(f"""#!/bin/sh
set -eu
if [ -n "${{REX_BLOCK:-}}" ] && [ -z "${{BROWSER:-}}" ] && [ -z "${{PLANNOTATOR_BROWSER:-}}" ]; then
  export BROWSER={shlex.quote(str(Path(alias).absolute()))}
fi
exec {shlex.quote(str(dest / 'pln-native'))} "$@"
""")
            pln.chmod(0o755)
    if "nvim" not in enabled:
        return
    shutil.copy2(ROOT / "scripts/install.py", dest / "manage.py")
    launcher = commands / "tessera"
    launcher.write_text(f"""#!/bin/sh
set -eu
export TESSERA_BUNDLE={shlex.quote(str(dest))}
case "${{1:-}}" in
  doctor|modules|rollback|editor) exec python3 "$TESSERA_BUNDLE/manage.py" "$@" ;;
esac
""")
    launcher.chmod(0o755)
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
    launcher.write_text(launcher.read_text() + f"""export PATH="$TESSERA_BUNDLE/bin:$PATH"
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
    group.add_argument("--rollback", metavar="BUILD")
    group.add_argument("--list-builds", action="store_true")
    group.add_argument("--doctor", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--prefix", type=Path, default=Path.home() / ".local/opt/tessera")
    if Path(__file__).name == "manage.py":
        import sys
        if sys.argv[1:] == ["editor"]:
            return_to_editor()
        opts = {"doctor": "--doctor", "modules": "--list-builds", "rollback": "--rollback"}
        if len(sys.argv) < 2 or sys.argv[1] not in opts or len(sys.argv) != (3 if sys.argv[1] == "rollback" else 2):
            parser.error("Use tessera doctor, modules, editor or rollback BUILD")
        args = parser.parse_args(["--prefix", str(ROOT), opts[sys.argv[1]], *sys.argv[2:]])
    else:
        args = parser.parse_args()
    prefix = args.prefix.expanduser().resolve()
    active = prefix / "current"
    if os.path.lexists(active) and not (active.is_symlink() and
            active.resolve().parent == prefix and (active / "selection.json").is_file()):
        parser.error(f"Unmanaged destination: {active}")
    if args.list_builds:
        for dest in builds(prefix):
            print("*" if dest == active.resolve() else " ", dest.name,
                  ", ".join(json.loads((dest / "selection.json").read_text())))
        return
    if args.rollback is not None:
        dest = next((d for d in builds(prefix) if d.name == args.rollback), None)
        if not dest:
            parser.error("Choose an installed build from --list-builds")
        print("Activate:", dest)
        if not args.dry_run:
            activate(dest, active)
        return
    if args.doctor:
        if not active.exists():
            parser.error("No active build")
        doctor(active.resolve())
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
        activate(dest, active)
    except Exception:
        shutil.rmtree(dest)
        raise
    print("Installed:", dest)
    print("export PATH=" + shlex.quote(str(active / "bin")) + ':$PATH')
    if "rex" in enabled:
        print("Load the shortcuts from Rex init.lua: dofile(" + json.dumps(str(active / "rex.lua")) + ")")


if __name__ == "__main__":
    main()
