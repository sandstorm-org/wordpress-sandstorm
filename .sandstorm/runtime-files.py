"""Collect Debian runtime executables, PHP modules and their shared libraries in the build VM."""
from pathlib import Path
import re
import shutil
import subprocess

paths = set()

def include(path):
    path = Path(path)
    path = path.parent.resolve(strict=True) / path.name
    paths.add(str(path).lstrip("/"))
    if path.is_symlink():
        include(path.parent / path.readlink())

programs = """bash sh cat cp flock head kill mkdir mktemp mv nginx php8.4 php-fpm8.4
rm rmdir sleep sqlite3 wget""".split()
binaries = [Path(shutil.which(name, path="/usr/sbin:/usr/bin")) for name in programs]
binaries += list(Path("/usr/lib/php").glob("*/*.so"))
binaries.extend([Path("/opt/app/build/powerbox-http-proxy"), Path("/opt/app/.sandstorm/utils/get-public-id")])
for path in binaries:
    include(path)
    libs = subprocess.check_output(["ldd", path], text=True)
    if "not found" in libs:
        raise RuntimeError(libs)
    for dep in re.findall(r"(/[^\s]+) \(0x", libs):
        include(dep)
for path in ["/bin", "/lib", "/lib64", "/sbin", "/etc/localtime", "/etc/ld.so.cache"]:
    include(path)
for conf in Path("/etc/php/8.4").rglob("*.ini"):
    include(conf)
Path("/opt/wordpress-sandstorm-build/runtime-files.list").write_text("\n".join(sorted(paths)) + "\n")
