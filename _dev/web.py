"""The web version of Meter Down: build it, and publish it on GitHub Pages.

    python _dev/web.py build     export to export/web (Godot's standard 4.8 build: the .NET one cannot export to the web)
    python _dev/web.py deploy    put export/web on the gh-pages branch and push it
                                 (served at https://adityagovilkar-debug.github.io/meterdown/)

The page fetches the city's 760 blocks from squares/ beside it as you drive (scripts/streets.gd, net_base), so the
.pck holds only the rest of data/ (~26 MB). The export template is in _dev/web/templates (gitignored): the web parts
of Godot's official export templates for 4.8-stable (Godot_v4.8-stable_export_templates.tpz).

gh-pages is built from the repo's own objects (a separate index, export/web as the work tree), so the city blocks,
which are the same bytes as data/squares/ on main, are never uploaded a second time: a deploy sends the new .pck,
.wasm and .js only.
"""
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "export", "web")
GODOT = os.environ.get("GODOT_WEB", r"C:/Users/Aditya/Desktop/Aditya/3. Godot/Godot 4.8/Godot_v4.8-stable_win64_console.exe")
TEMPLATE = os.path.join(ROOT, "_dev", "web", "templates", "web_nothreads_release.zip")


def build() -> None:
    if not os.path.exists(TEMPLATE):
        sys.exit("No export template at %s: unpack templates/web_nothreads_release.zip from the 4.8-stable .tpz there" % TEMPLATE)
    os.makedirs(OUT, exist_ok=True)
    r = subprocess.run([GODOT, "--headless", "--path", ROOT, "--export-release", "Web", os.path.join(OUT, "index.html")],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    bad = [l for l in (r.stdout + r.stderr).splitlines() if "ERROR" in l and "GodotMcpPlugin" not in l]
    if r.returncode != 0 or bad or not os.path.exists(os.path.join(OUT, "index.pck")):
        print("\n".join(bad[:20]) or (r.stdout + r.stderr)[-3000:])
        sys.exit("export failed")
    # the city blocks, fetched by the page as you drive: copy only what changed
    src = os.path.join(ROOT, "data", "squares")
    dst = os.path.join(OUT, "squares")
    os.makedirs(dst, exist_ok=True)
    have = set(os.listdir(src))
    for name in os.listdir(dst):
        if name not in have:
            os.remove(os.path.join(dst, name))
    copied = 0
    for name in have:
        a, b = os.path.join(src, name), os.path.join(dst, name)
        if not os.path.exists(b) or os.path.getsize(a) != os.path.getsize(b) or os.path.getmtime(a) > os.path.getmtime(b):
            shutil.copy2(a, b)
            copied += 1
    lic = os.path.join(OUT, "licenses")
    os.makedirs(lic, exist_ok=True)
    for name in os.listdir(os.path.join(ROOT, "fonts")):
        if name.endswith(".txt"):
            shutil.copy2(os.path.join(ROOT, "fonts", name), os.path.join(lic, name))
    open(os.path.join(OUT, ".nojekyll"), "w").close()   # serve the files as they are
    mb = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if os.path.isfile(os.path.join(OUT, f))) / 1e6
    print("built export/web: %.1f MB of page, engine and data, %d city blocks (%d copied)" % (mb, len(have), copied))


def git(*args: str, env: dict | None = None) -> str:
    r = subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, env=env)
    if r.returncode != 0:
        sys.exit("git %s: %s" % (" ".join(args), r.stderr.strip()))
    return r.stdout.strip()


def deploy() -> None:
    if not os.path.exists(os.path.join(OUT, "index.pck")):
        sys.exit("Nothing built yet: python _dev/web.py build")
    env = dict(os.environ, GIT_INDEX_FILE=os.path.join(ROOT, ".git", "gh-pages.index"), GIT_WORK_TREE=OUT)
    git("read-tree", "--empty", env=env)
    git("add", "-A", "--force", ".", env=env)
    tree = git("write-tree", env=env)
    parent = subprocess.run(["git", "-C", ROOT, "rev-parse", "--verify", "-q", "refs/heads/gh-pages"],
                            capture_output=True, text=True).stdout.strip()
    if parent and git("rev-parse", parent + "^{tree}") == tree:
        print("gh-pages already has this build")
    else:
        main = git("rev-parse", "--short", "HEAD")
        args = ["commit-tree", tree, "-m", "Web build of %s" % main]
        if parent:
            args += ["-p", parent]
        commit = git(*args)
        git("update-ref", "refs/heads/gh-pages", commit)
        print("gh-pages is now %s (built from %s)" % (commit[:7], main))
    r = subprocess.run(["git", "-C", ROOT, "push", "origin", "gh-pages"], text=True)
    if r.returncode != 0:
        sys.exit("push failed")
    print("pushed: https://adityagovilkar-debug.github.io/meterdown/ (Pages takes a minute or two)")


if __name__ == "__main__":
    {"build": build, "deploy": deploy}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()
