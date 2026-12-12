"""Build the static site and interactive studio for Pages (GitHub + GitLab + ChatGPT Sites)."""
import json
import os
import shutil
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "dist"
SITE_URL = os.environ.get(
    "SITE_URL",
    os.environ.get("CI_PAGES_URL", "https://ykz2111.github.io/iVisualStudio"),
).rstrip("/")
parsed = urlparse(SITE_URL)
if parsed.scheme not in {"http", "https"} or not parsed.netloc:
    raise ValueError("SITE_URL/CI_PAGES_URL must be an absolute HTTP or HTTPS URL")

if OUTPUT.exists():
    shutil.rmtree(OUTPUT)
shutil.copytree(ROOT / "site", OUTPUT)

# Keep the previous marketing homepage published at /home.html for old links.
home = OUTPUT / "home.html"
home.write_text(
    (OUTPUT / "index.html").read_text().replace("@@SITE_URL@@", SITE_URL)
)

# The Surface kit playground is the landing page on both Pages hosts. It lives in
# brand/studio, so its parent-relative links become site-root links here.
playground = (ROOT / "brand" / "studio" / "surface-kit.html").read_text()
for before, after in (
    ('href="../../ide-mobile-studio-regenerated.html"', 'href="./ide-mobile-studio.html"'),
    ('href="../../ide-mobile-studio.html"', 'href="./ide-mobile-studio.html"'),
    ('href="forge2.html"', 'href="./brand/studio/forge2.html"'),
    ('href="playground-v5.html"', 'href="./brand/studio/playground-v5.html"'),
    ('href="../buttons/playground.html"', 'href="./brand/buttons/playground.html"'),
    ('href="../favicon.ico"', 'href="./brand/favicon.ico"'),
    ('href="../tokens.css"', 'href="./brand/tokens.css"'),
    ('src="../ide-icon-64.png"', 'src="./brand/ide-icon-64.png"'),
):
    if before not in playground:
        raise ValueError(f"surface-kit.html no longer links {before}")
    playground = playground.replace(before, after)
(OUTPUT / "index.html").write_text(playground)

# The previous landing page (Asset Forge 2) stays published at /forge.html.
forge = (ROOT / "brand" / "studio" / "forge2.html").read_text()
for before, after in (
    ('href="../../index.html"', 'href="./"'),
    ('href="../../ide-mobile-studio.html"', 'href="./ide-mobile-studio.html"'),
    ('href="../buttons/playground.html"', 'href="./brand/buttons/playground.html"'),
    ('href="playground-v5.html"', 'href="./brand/studio/playground-v5.html"'),
    ('href="surface-kit.html"', 'href="./brand/studio/surface-kit.html"'),
    ('href="../favicon.ico"', 'href="./brand/favicon.ico"'),
    ('href="../tokens.css"', 'href="./brand/tokens.css"'),
    ('src="../ide-icon-32.png"', 'src="./brand/ide-icon-32.png"'),
):
    if before not in forge:
        raise ValueError(f"forge2.html no longer links {before}")
    forge = forge.replace(before, after)
(OUTPUT / "forge.html").write_text(forge)

studio = (ROOT / "ide-mobile-studio.html").read_text()
studio = studio.replace(
    "</head>", '<link rel="stylesheet" href="./studio.css">\n</head>'
)
studio = studio.replace(
    '<div class="topbar-left">',
    '<div class="topbar-left"><a class="btn" href="./">Website</a>',
)
(OUTPUT / "ide-mobile-studio.html").write_text(studio)

# Standalone Groove Labs / ykz21 studio; keep the original IDE playground intact.
shutil.copy2(ROOT / "groove-labs-brand-studio.html", OUTPUT / "groove-labs-brand-studio.html")

# Keep the button editor and the SVGs it previews at the same relative URLs.
shutil.copytree(ROOT / "brand" / "buttons", OUTPUT / "brand" / "buttons", ignore=shutil.ignore_patterns("*.md"))

shutil.copytree(ROOT / "brand" / "studio", OUTPUT / "brand" / "studio")

# The studio uses the shared tokens, favicons, and these three linked documents.
(OUTPUT / "brand").mkdir(exist_ok=True)
for name in (
    "tokens.css",
    "favicon.ico",
    "ide-icon-16.png",
    "ide-icon-32.png",
    "ide-icon-64.png",
    "apple-touch-icon.png",
    "og-image.png",
):
    src = ROOT / "brand" / name
    if src.exists():
        shutil.copy2(src, OUTPUT / "brand" / name)
(OUTPUT / "docs").mkdir(exist_ok=True)
for name in ("IOS-PORT-PLAN.md", "CONVERSATION-EXPORT.md", "PROJECT-CHAT-SUMMARY.md"):
    src = ROOT / "docs" / name
    if src.exists():
        shutil.copy2(src, OUTPUT / "docs" / name)

# Resolve visible slots from slots.json: decided/ first, then placeholders.
slots_path = ROOT / "site" / "assets" / "slots.json"
if slots_path.exists():
    slots = json.loads(slots_path.read_text())
    decided_dir = ROOT / "site" / "assets" / "decided"
    visible_out = OUTPUT / "assets" / "visible"
    visible_out.mkdir(parents=True, exist_ok=True)
    for slot, info in (slots.get("visible") or {}).items():
        asset = info.get("asset")
        decided = info.get("decided")
        src = None
        if decided:
            cand = decided_dir / decided
            if cand.exists():
                src = cand
        if src is None and asset:
            # look in decided dir for <asset>.svg first
            cand = decided_dir / (asset + ".svg")
            if cand.exists():
                src = cand
        if src is None:
            # placeholder
            cand = ROOT / "site" / "assets" / "placeholders" / (asset + ".svg")
            if cand.exists():
                src = cand
        if src is None:
            cand = ROOT / "site" / "assets" / "placeholders" / (slot + ".svg")
            if cand.exists():
                src = cand
        if src is not None:
            shutil.copy2(src, visible_out / (slot + ".svg"))

# ChatGPT Sites hosting manifest.
openai_dir = OUTPUT / ".openai"
openai_dir.mkdir(exist_ok=True)
(openai_dir / "hosting.json").write_text('{"static":{"directory":"dist"},"d1":null,"r2":null}\n')

print(f"Built Pages site in {OUTPUT} for {SITE_URL}")