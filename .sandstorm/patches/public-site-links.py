"""Use the published homepage for the block editor's explicit 'View site' actions."""
from pathlib import Path
import re
import sys

bundles = Path(sys.argv[1]) / "wp-includes/js/dist"
# Anchor each edit to the action that owns it. Other consumers of homeUrl include live previews.
actions = {
    "editor": [
        r'("View site"\),\s*url:\s*)(\w+)(,\s*openInNewTab:)',
        r'(href:\s*)(\w+)(,\s*target:\s*"_blank",\s*icon:\s*\w+,\s*onClick:\s*\w+,\s*children:\s*\[\s*\([^)]*\)\("View site"\))',
    ],
    "core-commands": [
        r'("core/view-site".*?window\.open\()(\w+)(,\s*"_blank"\))',
    ],
}
for name, patterns in actions.items():
    for suffix in (".js", ".min.js"):
        path = bundles / (name + suffix)
        source = path.read_text()
        for pattern in patterns:
            source, count = re.subn(pattern, r'\g<1>(window.sandstormPublicSiteUrl || \2)\3', source, flags=re.S)
            if count != 1:
                raise ValueError(f"Expected one View site action in {path}, found {count}")
        path.write_text(source)

# Core's preview fallback reads the canonical link, and its toolbar uses the
# editable slug template. Supply the REST view metadata only to those controls
# and to the actions shown immediately after saving.
for suffix in (".js", ".min.js"):
    path = bundles / ("editor" + suffix)
    source = path.read_text()

    def adapt(pattern, replacement):
        global source
        source, count = re.subn(pattern, replacement, source, flags=re.S)
        if count != 1:
            raise ValueError(f"Expected one post action in {path}, found {count}: {pattern}")

    adapt(r'(\w+)\s*=\s*(\w+)\((\w+),\s*"link"\)(?=,?\s*(?:;\s*if\s*\(|,?\1&&))',
          r'\1=\2(\3,"sandstorm_view")?.preview || \2(\3,"link")')
    adapt(r'(label:\s*)([^{};]+?"View Preview"\)\s*:\s*\w+\.labels\.view_item),\s*url:\s*(\w+)\.link',
          r'\1\3.sandstorm_view?.label || (\2), url:\3.sandstorm_view?.url || \3.link')
    adapt(r'(\w+)\s*=\s*(\w+)\?\.labels\?\.view_item(,|;)(.{0,180}?)(\w+)\.status\s*===\s*"future"\s*\?\s*(\w+)\(\5\)\s*:\s*\5\.link',
          r'\1=\5.sandstorm_view?.label || \2?.labels?.view_item\3\4\5.status==="future"?\6(\5):(\5.sandstorm_view?.url || \5.link)')
    adapt(r'permalink:\s*(\w+)\((\w+)\)\.getPermalink\(\),\s*isPublished:(.*?),\s*label:\s*(\w+)\?\.labels\?\.view_item',
          r'permalink:\1(\2).getCurrentPost().sandstorm_view?.url || \1(\2).getPermalink(),isPublished:\3,label:\1(\2).getCurrentPost().sandstorm_view?.label || \4?.labels?.view_item')
    # The save notice can lead publishers directly to the existing rebuild form.
    adapt(r'(\w+)\.push\(\{\s*label:\s*(\w+)\.sandstorm_view\?\.label(.*?)openInNewTab:\s*(?:true|!0)\s*\}\)',
          r'\1.push({label:\2.sandstorm_view?.label\3openInNewTab:true}, ...(\2.sandstorm_view?.rebuild ? [{label:window.sandstormEditorLabels?.regenerate || "Regenerate public site",url:\2.sandstorm_view.rebuild}] : []))')
    adapt(r'\(0,\s*\w+\.__\)\("is now live\."\)', '(window.sandstormEditorLabels?.saved || "is saved in WordPress.")')
    path.write_text(source)
