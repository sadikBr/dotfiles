"""Build the Midnight Bloom theme plugin using only Python's standard library."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo
from io import BytesIO
import json
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
RESOURCES = ROOT / "resources"

def build_archive(files):
    buffer = BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_DEFLATED) as archive:
        for name, data in sorted(files):
            entry = ZipInfo(name, date_time=(2026, 10, 3, 0, 0, 0))
            entry.compress_type = ZIP_DEFLATED
            entry.external_attr = 0o644 << 16
            archive.writestr(entry, data)
    return buffer.getvalue()

def main():
    descriptor = ET.parse(RESOURCES / "META-INF/plugin.xml").getroot()
    theme_path = descriptor.find("extensions/themeProvider").attrib["path"]
    theme = json.loads((RESOURCES / theme_path.lstrip("/")).read_text())
    scheme = ET.parse(RESOURCES / theme["editorScheme"].lstrip("/")).getroot()
    assert scheme.attrib["name"] == theme["name"] == "Midnight Bloom"
    assert theme["dark"] is True
    (ROOT / "Midnight Bloom.icls").write_bytes(
        (RESOURCES / theme["editorScheme"].lstrip("/")).read_bytes()
    )
    version = descriptor.findtext("version")
    files = [(p.relative_to(RESOURCES).as_posix(), p.read_bytes())
             for p in RESOURCES.rglob("*") if p.is_file()]
    jar = build_archive(files)
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    (dist / "midnight-bloom.jar").write_bytes(jar)
    package = build_archive([("midnight-bloom/lib/midnight-bloom.jar", jar)])
    output = dist / f"midnight-bloom-{version}.zip"
    output.write_bytes(package)
    print(output)

if __name__ == "__main__":
    main()
