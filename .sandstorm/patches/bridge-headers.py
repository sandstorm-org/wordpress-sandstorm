"""Adapt WordPress's shipped REST clients to Sandstorm's HTTP header allowlist."""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1]) / "wp-includes/js"
for stem in ("api-request", "wp-api", "wp-util", "dist/api-fetch", "dist/block-library", "dist/core-data"):
    for extension in (".js", ".min.js"):
        path = root / (stem + extension)
        source = path.read_text()
        adapted, count = re.subn(r"x-wp-(nonce|totalpages|total|upload-attachment-id)\b",
                                 r"x-sandstorm-app-wp-\1", source, flags=re.IGNORECASE)
        if not count:
            raise ValueError(f"Expected WordPress REST headers in {path}")
        if stem == "dist/api-fetch":
            adapted, count = re.subn(r"""headers\.get\((["'])link\1\)""",
                                     'headers.get("x-sandstorm-app-link")', adapted)
            if count != 1:
                raise ValueError(f"Expected pagination Link reader in {path}")
        path.write_text(adapted)
