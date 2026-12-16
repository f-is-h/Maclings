#!/usr/bin/env python3
"""把一个新版本插进 appcast.xml（放在最前，保留历史）。

只用标准库。由 scripts/sparkle-release.sh 调用，也可以单独跑：
  python3 scripts/sparkle/appcast.py --dmg build/release/Maclings-1.0.0.dmg \
      --version 1.0.0 --build 100 --signature <base64> [--notes notes.md] [--appcast appcast.xml]
"""
import argparse
import base64
import datetime
import email.utils
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import urlsplit

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)

REPO = "f-is-h/Maclings"
MIN_SYSTEM = "14.0"


def fail(msg):
    print(f"错误：{msg}", file=sys.stderr)
    sys.exit(1)


def version_tuple(value):
    if not re.fullmatch(r"\d+\.\d+\.\d+", value):
        raise ValueError(f"版本号要写成 X.Y.Z：{value!r}")
    return tuple(int(p) for p in value.split("."))


def require_https(url):
    parts = urlsplit(url)
    if parts.scheme != "https" or not parts.hostname or parts.username or parts.password or parts.fragment:
        raise ValueError(f"URL 必须是不带账号和片段的 HTTPS：{url}")


def add_item(appcast, *, dmg, version, build, signature, notes):
    version_tuple(version)
    if not re.fullmatch(r"\d+", build) or int(build) < 1:
        raise ValueError(f"build 号要是正整数：{build!r}")
    try:
        sig_bytes = base64.b64decode(signature, validate=True)
    except Exception:
        raise ValueError("签名不是合法的 base64")
    if len(sig_bytes) != 64:
        raise ValueError(f"EdDSA 签名解码后应是 64 字节，实际 {len(sig_bytes)}")
    length = dmg.stat().st_size
    if length <= 0:
        raise ValueError("DMG 是空文件")
    download_url = f"https://github.com/{REPO}/releases/download/v{version}/Maclings-{version}.dmg"
    release_url = f"https://github.com/{REPO}/releases/tag/v{version}"
    require_https(download_url)

    if appcast.exists():
        root = ET.parse(appcast).getroot()
        if root.tag != "rss":
            raise ValueError("appcast.xml 的根节点不是 rss")
        channel = root.find("channel")
        if channel is None:
            raise ValueError("appcast.xml 里没有 channel")
    else:
        root = ET.Element("rss", version="2.0")
        channel = ET.SubElement(root, "channel")
        ET.SubElement(channel, "title").text = "Maclings"
        ET.SubElement(channel, "link").text = f"https://github.com/{REPO}"
        ET.SubElement(channel, "description").text = "Maclings updates"

    builds, versions = [], []
    for item in channel.findall("item"):
        b = item.findtext(f"{{{SPARKLE}}}version")
        v = item.findtext(f"{{{SPARKLE}}}shortVersionString")
        if b is None or not b.isdigit() or v is None:
            raise ValueError("已有条目的 build 号或版本号不合法")
        builds.append(int(b))
        versions.append(version_tuple(v))
    if builds and int(build) <= max(builds):
        raise ValueError(f"build 号 {build} 必须大于已发布的最大值 {max(builds)}")
    if versions and version_tuple(version) <= max(versions):
        raise ValueError(f"版本号 {version} 必须大于已发布的最大值 {'.'.join(map(str, max(versions)))}")

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Maclings {version}"
    ET.SubElement(item, "pubDate").text = email.utils.format_datetime(datetime.datetime.now(datetime.timezone.utc))
    ET.SubElement(item, f"{{{SPARKLE}}}version").text = build
    ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = version
    ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = MIN_SYSTEM
    ET.SubElement(item, "link").text = release_url
    if notes:
        ET.SubElement(item, "description", {f"{{{SPARKLE}}}format": "markdown"}).text = notes
    ET.SubElement(item, "enclosure", {
        "url": download_url,
        "length": str(length),
        "type": "application/octet-stream",
        f"{{{SPARKLE}}}edSignature": signature,
    })
    # 插在已有的第一个 item 之前（channel 头部三个元素之后）
    first = next((i for i, e in enumerate(channel) if e.tag == "item"), len(channel))
    channel.insert(first, item)
    ET.indent(root)
    tmp = appcast.with_name(appcast.name + ".tmp")
    ET.ElementTree(root).write(tmp, encoding="utf-8", xml_declaration=True)
    tmp.replace(appcast)
    return download_url, length


def main():
    root = Path(__file__).resolve().parent.parent.parent
    p = argparse.ArgumentParser(description="往 appcast.xml 插入新版本条目")
    p.add_argument("--dmg", required=True, help="签名过的 DMG 路径")
    p.add_argument("--version", required=True, help="CFBundleShortVersionString，如 1.0.0")
    p.add_argument("--build", required=True, help="CFBundleVersion，如 100")
    p.add_argument("--signature", required=True, help="sign_update 输出的 EdDSA 签名（base64）")
    p.add_argument("--notes", help="发布说明 markdown 文件（可选）")
    p.add_argument("--appcast", default=str(root / "appcast.xml"), help="appcast 路径，默认仓库根 appcast.xml")
    a = p.parse_args()
    dmg = Path(a.dmg)
    if not dmg.is_file():
        fail(f"找不到 DMG：{dmg}")
    notes = None
    if a.notes:
        notes_path = Path(a.notes)
        if not notes_path.is_file():
            fail(f"找不到发布说明：{notes_path}")
        notes = notes_path.read_text(encoding="utf-8").strip() or None
    try:
        url, length = add_item(Path(a.appcast), dmg=dmg, version=a.version, build=a.build,
                               signature=a.signature.strip(), notes=notes)
    except ValueError as e:
        fail(str(e))
    print(f"已写入 {a.appcast}：Maclings {a.version}（build {a.build}，{length} 字节）")
    print(f"下载地址：{url}")


if __name__ == "__main__":
    main()
