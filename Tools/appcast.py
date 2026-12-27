#!/usr/bin/env python3
"""Writes the update feed for the version in Info.plist, with its notes from CHANGELOG.md.
usage: appcast.py <zip> <EdDSA signature> <download URL> > appcast.xml"""
import html, os, plistlib, re, sys
from email.utils import formatdate

zip_path, signature, url = sys.argv[1:]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
info = plistlib.load(open(f"{root}/Info.plist", "rb"))
version = info["CFBundleShortVersionString"]


def notes(version):
    """The bullets and paragraphs under "## version", as HTML."""
    text = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
    match = re.search(rf"^## {re.escape(version)}\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    if not match:
        sys.exit(f"CHANGELOG.md has no section for {version}")
    out, in_list = [], False
    for line in filter(None, map(str.strip, match[1].splitlines())):
        if re.fullmatch(r"\d{4}-\d\d-\d\d", line):
            continue
        item = line.startswith("- ")
        if item != in_list:
            out.append("<ul>" if item else "</ul>")
            in_list = item
        body = html.escape(line[2:] if item else line, quote=False)
        body = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", body)
        body = re.sub(r"\*(.+?)\*", r"<i>\1</i>", body)
        out.append(f"<li>{body}</li>" if item else f"<p>{body}</p>")
    return "\n".join(out + ["</ul>"] * in_list)


print(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
<title>Hands Off</title>
<item>
<title>{version}</title>
<pubDate>{formatdate(localtime=False, usegmt=True)}</pubDate>
<sparkle:version>{info["CFBundleVersion"]}</sparkle:version>
<sparkle:shortVersionString>{version}</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>{info["LSMinimumSystemVersion"]}</sparkle:minimumSystemVersion>
<sparkle:fullReleaseNotesLink>https://github.com/benskaa/hands-off/blob/main/CHANGELOG.md</sparkle:fullReleaseNotesLink>
<description><![CDATA[{notes(version)}]]></description>
<enclosure url="{html.escape(url)}" length="{os.path.getsize(zip_path)}" type="application/octet-stream" sparkle:edSignature="{signature}"/>
</item>
</channel>
</rss>""")
