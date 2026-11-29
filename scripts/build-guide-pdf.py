from html.parser import HTMLParser
from pathlib import Path
import re
import subprocess

import pymupdf
from pypdf import PdfReader

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "out" / "pdf" / "Wi-Fi-Usage-Checker-Guide.pdf"
WIDTH, HEIGHT = 300, 533
MARGIN = 26
GUIDE_SECTIONS = ("current", "startup", "history")
WIKI_PAGES = ("Home", "Read-current-usage", "Run-the-collector", "Read-local-history")


class GuideParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.section = None
        self.block = None
        self.parts = []
        self.sections = {}

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "section" and attrs.get("id") in GUIDE_SECTIONS:
            self.section = attrs["id"]
            self.sections[self.section] = []
        if self.section and tag in {"h2", "p", "pre", "label", "option"}:
            self.block = tag
            self.parts = []

    def handle_data(self, text):
        if self.block:
            self.parts.append(text)

    def handle_endtag(self, tag):
        if self.section and tag == self.block:
            self.sections[self.section].append(" ".join("".join(self.parts).split()))
            self.block = None
        if tag == "section":
            self.section = None


def markdown(path):
    title, body = path.read_text(encoding="utf-8").split("\n", 1)
    items = []
    for block in re.split(r"\n\s*\n", body):
        if not block.strip():
            continue
        for line in block.splitlines() if block.startswith(("- ", "|")) else [block]:
            if re.fullmatch(r"[\s|:-]+", line):
                continue
            text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", line)
            if text.startswith("|"):
                text = " - ".join(part.strip() for part in text.strip("|").split("|"))
            items.append(" ".join(text.replace("`", "").split()))
    return title.removeprefix("# "), items


def chapter_data():
    guide = GuideParser()
    guide.feed((ROOT / "docs" / "index.html").read_text(encoding="utf-8"))
    if set(guide.sections) != set(GUIDE_SECTIONS):
        raise ValueError("Guide section inventory differs from the reviewed source.")
    for identifier in GUIDE_SECTIONS:
        title, *paragraphs = guide.sections[identifier]
        yield title, paragraphs
    yield markdown(ROOT / "docs" / "feature-status.md")
    wiki_root = ROOT / "docs" / "wiki" / "pending"
    if {p.stem for p in wiki_root.glob("*.md")} != set(WIKI_PAGES) | {"README"}:
        raise ValueError("Prepared wiki page inventory differs from the reviewed source.")
    for name in WIKI_PAGES:
        yield markdown(wiki_root / (name + ".md"))


def wrapped(text, size, width):
    line = ""
    for word in text.split():
        candidate = f"{line} {word}".strip()
        if pymupdf.get_text_length(candidate, fontname="helv", fontsize=size) <= width:
            line = candidate
        else:
            if line:
                yield line
            line = ""
            while pymupdf.get_text_length(word, fontname="helv", fontsize=size) > width:
                cut = next(i for i in range(len(word) - 1, 0, -1)
                           if pymupdf.get_text_length(word[:i], "helv", size) <= width)
                yield word[:cut]
                word = word[cut:]
            line = word
    if line:
        yield line


def write_page(doc, title):
    page = doc.new_page(width=WIDTH, height=HEIGHT)
    page.draw_rect(pymupdf.Rect(0, 0, WIDTH, 7), color=None, fill=(0.13, 0.30, 0.37))
    y = 46
    for line in wrapped(title, 20, WIDTH - 2 * MARGIN):
        page.insert_text((MARGIN, y), line, fontsize=20, fontname="helv", color=(0.12, 0.24, 0.30))
        y += 25
    return page, y + 7


def build():
    chapters = list(chapter_data())
    doc = pymupdf.open()
    source = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    doc.set_metadata({"title": "Wi-Fi Usage Checker guide", "subject": f"Documentation source {source}",
                      "creator": "Wi-Fi Usage Checker documentation build"})
    write_page(doc, "Wi-Fi Usage Checker")
    targets = []
    for title, paragraphs in chapters:
        targets.append(doc.page_count)
        page, y = write_page(doc, title)
        for paragraph in paragraphs:
            for line in wrapped(paragraph, 11, WIDTH - 2 * MARGIN):
                if y > HEIGHT - 48:
                    page, y = write_page(doc, title + " (continued)")
                page.insert_text((MARGIN, y), line, fontsize=11, fontname="helv")
                y += 15
            y += 7

    cover = doc[0]
    cover.insert_text((MARGIN, 90), "Operator guide and prepared wiki", fontsize=11)
    for index, ((title, _), target) in enumerate(zip(chapters, targets), 1):
        y = 119 + (index - 1) * 28
        cover.insert_text((MARGIN, y), f"{index}. {title}", fontsize=10, color=(0.09, 0.34, 0.46))
        cover.insert_link({"kind": pymupdf.LINK_GOTO, "from": pymupdf.Rect(MARGIN, y - 12, WIDTH - MARGIN, y + 4),
                           "page": target, "to": pymupdf.Point(0, 0)})
    for index in range(1, doc.page_count):
        page = doc[index]
        page.insert_text((MARGIN, HEIGHT - 18), "Contents", fontsize=10, color=(0.09, 0.34, 0.46))
        page.insert_text((WIDTH - MARGIN - 12, HEIGHT - 18), str(index + 1), fontsize=10)
        page.insert_link({"kind": pymupdf.LINK_GOTO,
                          "from": pymupdf.Rect(MARGIN, HEIGHT - 31, MARGIN + 58, HEIGHT - 13),
                          "page": 0, "to": pymupdf.Point(0, 0)})
    doc.set_toc([[1, title, target + 1] for (title, _), target in zip(chapters, targets)])
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    doc.save(OUTPUT, garbage=4, deflate=True)
    doc.close()

    reader = PdfReader(OUTPUT)
    for page in reader.pages:
        if (float(page.mediabox.width), float(page.mediabox.height)) != (WIDTH, HEIGHT):
            raise ValueError("PDF page does not match the phone-size edition.")
    with pymupdf.open(OUTPUT) as proof:
        if [link["page"] for link in proof[0].get_links()] != targets:
            raise ValueError("A contents link does not lead to its chapter.")
        if any([link["page"] for link in page.get_links()] != [0] for page in proof[1:]):
            raise ValueError("A chapter page is missing its contents link.")
        if [entry[1] for entry in proof.get_toc()] != [title for title, _ in chapters]:
            raise ValueError("The outline omits a guide or wiki entry.")
    print(f"{OUTPUT}: {len(reader.pages)} pages, {len(chapters)} verified contents destinations.")


if __name__ == "__main__":
    build()
