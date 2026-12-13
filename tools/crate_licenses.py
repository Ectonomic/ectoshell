# Copies each listed crate's own license files from the source cargo built it from into a folder of its own.
# The sources are the ones cargo unpacked to build it, in its registry and git folders under CARGO_HOME.
# Usage: crate_licenses.py <list of "name version" lines> <out folder>
import glob, os, shutil, sys

want = {tuple(line.split()) for line in open(sys.argv[1]) if line.strip()}
out = sys.argv[2]
named_only = []
MIT = """Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""
home = os.environ.get("CARGO_HOME") or os.path.expanduser("~/.cargo")
not_found = []
for name, version in sorted(want):
    p = {"name": name, "version": version}
    folders = glob.glob(os.path.join(home, "registry", "src", "*", f"{name}-{version}"))
    folders += [os.path.dirname(m) for m in glob.glob(os.path.join(home, "git", "checkouts", "*", "*", "**", "Cargo.toml"), recursive=True)
                if f'name = "{name}"' in open(m).read() and f'version = "{version}"' in open(m).read()]
    if not folders:
        not_found.append(f"{name} {version}")
        continue
    folder = folders[0]
    p["license"] = next((line.split("=", 1)[1].strip().strip('"') for line in open(os.path.join(folder, "Cargo.toml"))
                         if line.startswith("license =")), None)
    dest = os.path.join(out, p["name"] + "-" + p["version"])
    os.makedirs(dest, exist_ok=True)
    for f in os.listdir(folder):
        if not f.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "UNLICENSE")):
            continue
        path = os.path.join(folder, f)
        if os.path.isfile(path):
            shutil.copy(path, dest)
        elif os.path.isdir(path):
            for g in os.listdir(path):
                shutil.copy(os.path.join(path, g), os.path.join(dest, f + "-" + g))
    if not os.listdir(dest):
        named_only.append(p["name"])
        stated = p.get("license") or "not stated"
        # The crate ships no license file. Where it offers MIT, the MIT text is written with the copyright holders its
        # own files name (SPDX-FileCopyrightText), which is what MIT asks every copy to carry.
        holders = set()
        for root, _, files in os.walk(folder):
            for f in files:
                try:
                    for line in open(os.path.join(root, f), errors="ignore"):
                        if "SPDX-FileCopyrightText:" in line:
                            holders.add(line.split("SPDX-FileCopyrightText:", 1)[1].strip().rstrip("*/ ").strip())
                except OSError:
                    pass
        if "MIT" in stated.split() and holders:
            names = sorted({h.split(" ", 1)[1] if h[:4].isdigit() else h for h in holders})
            years = sorted({h[:4] for h in holders if h[:4].isdigit()})
            lines = [f"Copyright (c) {years[0]}-{years[-1]} {n}" if years else f"Copyright (c) {n}" for n in names]
            open(os.path.join(dest, "LICENSE-MIT"), "w").write(
                f"{p['name']} {p['version']} is offered under {stated}; this copy is used under MIT.\n\nMIT License\n\n"
                + "\n".join(lines) + "\n\n" + MIT)
        else:
            open(os.path.join(dest, "LICENSE-STATED"), "w").write(
                f"{p['name']} {p['version']} ships no license file. Its manifest states its license as: {stated}\n")
if not_found:
    sys.exit("FAILED: no source found for " + ", ".join(not_found))
if named_only:
    print("crates that ship no license file (MIT text written with the holders their files name, or the stated license):", ", ".join(named_only))
