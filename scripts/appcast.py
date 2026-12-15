#!/usr/bin/env python3
"""The update feed for one release, with its notes from CHANGELOG.md.

  scripts/appcast.py VERSION BUILD ZIP SIGNATURE   # appcast.xml, to standard output
  scripts/appcast.py --notes VERSION               # only the notes, as HTML
"""
import html, os, re, sys
from email.utils import formatdate

REPO = "https://github.com/c-hri-sw-u/Nightshift"


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", text)
    return re.sub(r"\[([^\]]+)\]\((https?://[^)\s]+)\)", r'<a href="\2">\1</a>', text)


def notes(version):
    log = open(os.path.join(os.path.dirname(__file__), "..", "CHANGELOG.md"), encoding="utf-8").read()
    found = re.search(rf"^## {re.escape(version)}[ \t]*\n(.*?)(?=^## |\Z)", log, re.M | re.S)
    if not found or not found[1].strip():
        sys.exit(f"CHANGELOG.md has no notes under '## {version}'.")
    out, in_list = [], False
    for line in found[1].strip().splitlines():
        item = line.startswith("- ")
        if in_list and not item:
            out.append("</ul>")
        if item and not in_list:
            out.append("<ul>")
        in_list = item
        if item:
            out.append(f"<li>{inline(line[2:])}</li>")
        elif line.startswith("### "):
            out.append(f"<h3>{inline(line[4:])}</h3>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
    return "\n".join(out + ["</ul>"] * in_list)


if len(sys.argv) == 3 and sys.argv[1] == "--notes":
    print(notes(sys.argv[2]))
elif len(sys.argv) == 5:
    version, build, archive, signature = sys.argv[1:]
    base = os.environ.get("DOWNLOADS", f"{REPO}/releases/download/v{version}")
    print(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Nightshift</title>
    <item>
      <title>{version}</title>
      <pubDate>{formatdate()}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.2</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>{REPO}/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[
{notes(version)}
      ]]></description>
      <enclosure url="{base}/{os.path.basename(archive)}" length="{os.path.getsize(archive)}" type="application/octet-stream" sparkle:edSignature="{signature}"/>
    </item>
  </channel>
</rss>""")
else:
    sys.exit(__doc__)
