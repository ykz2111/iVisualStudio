"""Build the static site and interactive studio for Pages (GitHub + GitLab)."""

import os
from pathlib import Path
import shutil
from urllib.parse import urlparse


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "public"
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
index = OUTPUT / "index.html"
index.write_text(index.read_text().replace("@@SITE_URL@@", SITE_URL))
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
    shutil.copy2(ROOT / "brand" / name, OUTPUT / "brand" / name)
(OUTPUT / "docs").mkdir()
for name in ("IOS-PORT-PLAN.md", "CONVERSATION-EXPORT.md", "PROJECT-CHAT-SUMMARY.md"):
    shutil.copy2(ROOT / "docs" / name, OUTPUT / "docs" / name)

print(f"Built Pages site in {OUTPUT} for {SITE_URL}")
