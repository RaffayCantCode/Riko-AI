"""Modular multi-format document & manga extractor (streaming, low-RAM).

Supported formats:
- PDF (.pdf): Text-based, illustrated, scanned, and manga PDFs (via PyMuPDF / fitz with pypdf fallback).
- Word OOXML (.docx): Preserves headings, paragraphs, tables, reading order, and embedded images (stdlib zipfile+xml).
- Legacy Word (.doc): Extracts readable paragraphs from binary Word 97-2003 documents safely.
- Markdown (.md, .markdown): Preserves chapters/headings and reading order.
- Plain text (.txt): Preserves chapters and paragraphs.
- Comic/Manga archives (.cbz) and image folders containing .png/.jpg/.jpeg/.webp pages in natural numeric order.
"""

from dataclasses import dataclass, field
import hashlib
import os
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET
import zipfile
from typing import Callable, Dict, List, Optional, Tuple

from PIL import Image

SUPPORTED_FILE_EXTENSIONS = {".txt", ".md", ".markdown", ".pdf", ".docx", ".doc", ".cbz"}
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".bmp"}
IGNORED_FILENAMES = {"readme.md", "readme.txt", "desktop.ini", "thumbs.db"}

COVER_SIZE = (128, 176)
MAX_PDF_PAGE_IMAGES_TO_RENDER = 120  # Safety cap for huge PDFs; pages rendered on demand/cached


def natural_sort_key(text: str) -> List[object]:
    """Natural numeric sort so 'page_2.png' always precedes 'page_10.png'."""
    return [int(part) if part.isdigit() else part.lower() for part in re.split(r"(\d+)", text)]


def compute_source_hash(path: Path) -> str:
    """Fast streaming SHA-256 fingerprint for a file or manga folder (duplicate & rename detection)."""
    h = hashlib.sha256()
    if path.is_dir():
        files = sorted(
            (p for p in path.iterdir() if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS),
            key=lambda p: natural_sort_key(p.name),
        )
        for f in files:
            st = f.stat()
            h.update(f.name.encode("utf-8", errors="ignore"))
            h.update(str(st.st_size).encode("ascii"))
            with f.open("rb") as src:
                h.update(src.read(65536))
        return h.hexdigest()

    with path.open("rb") as src:
        while True:
            buf = src.read(1024 * 1024)
            if not buf:
                break
            h.update(buf)
    return h.hexdigest()


def is_manga_folder(folder: Path) -> bool:
    """Returns True if a directory directly contains supported image pages (e.g., a manga chapter/volume)."""
    if not folder.is_dir():
        return False
    img_count = sum(
        1 for p in folder.iterdir()
        if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS and p.name.lower() not in IGNORED_FILENAMES
    )
    return img_count >= 1


@dataclass
class ExtractedSection:
    chapter: str
    page_number: int
    text: str
    chunk_type: str = "text"  # text | table | visual | manga_page


@dataclass
class ExtractedPageImage:
    page_number: int
    image_path: Path
    page_hash: str
    is_manga_page: bool = False
    embedded_text: str = ""


@dataclass
class ExtractedDocument:
    title: str
    source_path: Path
    content_hash: str
    file_format: str            # pdf | docx | doc | md | txt | cbz | manga_folder
    doc_type: str               # book | manga | illustrated | document
    page_count: int = 1
    is_illustrated: bool = False
    is_manga: bool = False
    cover_path: Optional[Path] = None
    sections: List[ExtractedSection] = field(default_factory=list)
    page_images: List[ExtractedPageImage] = field(default_factory=list)


def _save_cover_thumbnail(img: Image.Image, dest: Path) -> Optional[Path]:
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
        rgb = img.convert("RGB")
        rgb.thumbnail(COVER_SIZE, Image.Resampling.LANCZOS)
        tmp = dest.with_suffix(".tmp.png")
        rgb.save(str(tmp), format="PNG", optimize=True)
        tmp.replace(dest)
        return dest
    except Exception:
        return None


def _hash_file_fast(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            b = f.read(262144)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def _detect_heading_in_text(line: str) -> Optional[str]:
    s = line.strip()
    if not s or len(s) > 100:
        return None
    if re.match(r"^(chapter|part|prologue|epilogue|act|section|book|volume)\b[\s\dIVXLC:.\-]*", s, re.I):
        return s
    return None


def _extract_txt_or_md(path: Path, is_md: bool) -> Tuple[List[ExtractedSection], int]:
    raw = path.read_text(encoding="utf-8", errors="replace")
    raw = re.sub(r"\r\n?", "\n", raw).strip()
    if not raw:
        return [], 0

    sections: List[ExtractedSection] = []
    cur_chapter = ""
    buf_lines: List[str] = []
    page_num = 1
    char_acc = 0

    def flush() -> None:
        nonlocal buf_lines, char_acc, page_num
        body = "\n".join(buf_lines).strip()
        if body:
            sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text=body))
            char_acc += len(body)
            page_num = max(1, (char_acc // 2200) + 1)
        buf_lines = []

    for line in raw.splitlines():
        if is_md:
            m = re.match(r"^(#{1,4})\s+(.+)$", line.strip())
            if m:
                flush()
                cur_chapter = m.group(2).strip()
                continue
        else:
            hd = _detect_heading_in_text(line)
            if hd:
                flush()
                cur_chapter = hd
                continue
        buf_lines.append(line)
    flush()
    return sections, max(1, page_num)


def _extract_docx(path: Path, cache_dir: Path) -> Tuple[List[ExtractedSection], List[ExtractedPageImage], Optional[Path], int]:
    """Zero-dependency OOXML extractor preserving headings, paragraphs, tables, and embedded images."""
    sections: List[ExtractedSection] = []
    page_images: List[ExtractedPageImage] = []
    cover_path: Optional[Path] = None

    W_NS = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"

    with zipfile.ZipFile(str(path), "r") as zf:
        # 1. Extract embedded images (illustrations, diagrams, charts)
        media_entries = sorted(
            [n for n in zf.namelist() if n.startswith("word/media/") and Path(n).suffix.lower() in IMAGE_EXTENSIONS],
            key=natural_sort_key,
        )
        img_dir = cache_dir / "pages"
        for idx, name in enumerate(media_entries[:40], start=1):
            try:
                data = zf.read(name)
                if len(data) < 256:
                    continue
                img_dir.mkdir(parents=True, exist_ok=True)
                ext = Path(name).suffix.lower()
                out_img = img_dir / f"docx_img_{idx:03d}{ext}"
                out_img.write_bytes(data)
                if cover_path is None:
                    with Image.open(out_img) as im:
                        cover_path = _save_cover_thumbnail(im, cache_dir / "cover.png")
                page_images.append(
                    ExtractedPageImage(
                        page_number=idx,
                        image_path=out_img,
                        page_hash=_hash_file_fast(out_img),
                        is_manga_page=False,
                    )
                )
            except Exception:
                continue

        # 2. Parse word/document.xml in exact document reading order (paragraphs + tables!)
        if "word/document.xml" not in zf.namelist():
            raise ValueError("Invalid DOCX file (missing word/document.xml)")

        root = ET.fromstring(zf.read("word/document.xml"))
        body = root.find(f"{W_NS}body")
        if body is None:
            return sections, page_images, cover_path, 1

        cur_chapter = ""
        para_buf: List[str] = []
        page_num = 1
        char_acc = 0

        def flush_paras() -> None:
            nonlocal para_buf, char_acc, page_num
            txt = "\n\n".join(para_buf).strip()
            if txt:
                sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text=txt))
                char_acc += len(txt)
                page_num = max(1, (char_acc // 2200) + 1)
            para_buf = []

        for child in body:
            if child.tag == f"{W_NS}p":
                # Check paragraph style for Headings
                pstyle = ""
                ppr = child.find(f"{W_NS}pPr")
                if ppr is not None:
                    ps = ppr.find(f"{W_NS}pStyle")
                    if ps is not None:
                        pstyle = ps.attrib.get(f"{W_NS}val", "")
                texts = [t.text for t in child.iter(f"{W_NS}t") if t.text]
                line = "".join(texts).strip()
                if not line:
                    continue
                if pstyle.lower().startswith("heading") or pstyle.lower() in ("title", "subtitle"):
                    flush_paras()
                    cur_chapter = line
                else:
                    para_buf.append(line)
            elif child.tag == f"{W_NS}tbl":
                flush_paras()
                rows_md: List[str] = []
                for tr in child.findall(f"{W_NS}tr"):
                    cells: List[str] = []
                    for tc in tr.findall(f"{W_NS}tc"):
                        cell_txt = " ".join(
                            "".join(t.text for t in p.iter(f"{W_NS}t") if t.text).strip()
                            for p in tc.findall(f"{W_NS}p")
                        ).strip()
                        cells.append(cell_txt.replace("|", "/"))
                    if any(cells):
                        rows_md.append("| " + " | ".join(cells) + " |")
                if rows_md:
                    if len(rows_md) >= 2:
                        cols = rows_md[0].count("|") - 1
                        sep = "| " + " | ".join(["---"] * max(1, cols)) + " |"
                        rows_md.insert(1, sep)
                    table_text = "\n".join(rows_md)
                    sections.append(
                        ExtractedSection(
                            chapter=cur_chapter,
                            page_number=page_num,
                            text=table_text,
                            chunk_type="table",
                        )
                    )
                    char_acc += len(table_text)
                    page_num = max(1, (char_acc // 2200) + 1)
        flush_paras()

    return sections, page_images, cover_path, max(1, page_num)


def _extract_doc_legacy(path: Path) -> Tuple[List[ExtractedSection], int]:
    """Safe pure-Python text extraction for legacy binary Word (.doc) documents."""
    raw = path.read_bytes()
    # First try decoding UTF-16LE runs (Word 97-2003 stores Unicode text in UTF-16LE streams)
    best_paragraphs: List[str] = []
    try:
        utf16_matches = re.findall(rb"(?:[\x20-\x7e\r\n\t]\x00){12,}", raw)
        for m in utf16_matches:
            decoded = m.decode("utf-16le", errors="ignore").replace("\r", "\n").strip()
            cleaned = re.sub(r"[ \t]+", " ", decoded)
            # Filter out OLE2 stream/metadata identifiers
            if len(cleaned) >= 16 and not cleaned.startswith(("Root Entry", "WordDocument", "Microsoft Word", "1Table", "0Table")):
                best_paragraphs.append(cleaned)
    except Exception:
        pass

    if not best_paragraphs:
        # Fallback: printable ASCII runs
        ascii_matches = re.findall(rb"[\x20-\x7e\r\n\t]{24,}", raw)
        for m in ascii_matches:
            decoded = m.decode("latin-1", errors="ignore").replace("\r", "\n").strip()
            if len(decoded) >= 24 and sum(c.isalpha() for c in decoded) > len(decoded) * 0.45:
                best_paragraphs.append(decoded)

    if not best_paragraphs:
        return [], 0

    sections: List[ExtractedSection] = []
    cur_chapter = ""
    buf: List[str] = []
    page_num = 1
    char_acc = 0
    for para in best_paragraphs:
        for line in para.splitlines():
            hd = _detect_heading_in_text(line)
            if hd:
                if buf:
                    txt = "\n\n".join(buf)
                    sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text=txt))
                    char_acc += len(txt)
                    page_num = max(1, (char_acc // 2200) + 1)
                    buf = []
                cur_chapter = hd
            elif line.strip():
                buf.append(line.strip())
    if buf:
        sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text="\n\n".join(buf)))
    return sections, max(1, page_num)


def _extract_pdf(
    path: Path,
    cache_dir: Path,
    progress_cb: Optional[Callable[[int], None]] = None,
) -> Tuple[List[ExtractedSection], List[ExtractedPageImage], Optional[Path], int, bool, bool]:
    """Streaming page-by-page PDF extractor supporting text, illustrated, scanned, and manga PDFs."""
    sections: List[ExtractedSection] = []
    page_images: List[ExtractedPageImage] = []
    cover_path: Optional[Path] = None
    cur_chapter = ""
    low_text_image_pages = 0
    total_image_pages = 0

    try:
        import pymupdf as fitz  # PyMuPDF
        doc = fitz.open(str(path))
        page_count = len(doc)
        if page_count == 0:
            doc.close()
            return sections, page_images, cover_path, 0, False, False

        # Extract TOC / chapter bookmarks if present
        toc_map: Dict[int, str] = {}
        try:
            for level, title, pno in doc.get_toc():
                if level <= 2 and pno >= 1 and title.strip():
                    toc_map.setdefault(int(pno), title.strip())
        except Exception:
            pass

        pages_dir = cache_dir / "pages"
        rendered_count = 0

        for idx in range(page_count):
            page_num = idx + 1
            if page_num in toc_map:
                cur_chapter = toc_map[page_num]

            page = doc.load_page(idx)
            text = (page.get_text("text") or "").strip()
            imgs = page.get_images(full=False)
            has_imgs = len(imgs) > 0

            # Generate cover thumbnail from page 1
            if page_num == 1:
                try:
                    pix = page.get_pixmap(dpi=96, alpha=False)
                    im = Image.frombytes("RGB", [pix.width, pix.height], pix.samples)
                    cover_path = _save_cover_thumbnail(im, cache_dir / "cover.png")
                except Exception:
                    pass

            if text:
                first_line = text.splitlines()[0].strip() if text.splitlines() else ""
                hd = _detect_heading_in_text(first_line)
                if hd and page_num not in toc_map:
                    cur_chapter = hd
                sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text=text))

            # Detect image-heavy / scanned / manga pages (render page to PNG for OCR + Vision AI)
            is_low_text = len(text) < 120
            if has_imgs or is_low_text:
                if has_imgs:
                    total_image_pages += 1
                if is_low_text and has_imgs:
                    low_text_image_pages += 1
                if rendered_count < MAX_PDF_PAGE_IMAGES_TO_RENDER:
                    pages_dir.mkdir(parents=True, exist_ok=True)
                    out_png = pages_dir / f"page_{page_num:04d}.png"
                    if not out_png.is_file():
                        pix = page.get_pixmap(dpi=140, alpha=False)
                        pix.save(str(out_png))
                    page_images.append(
                        ExtractedPageImage(
                            page_number=page_num,
                            image_path=out_png,
                            page_hash=_hash_file_fast(out_png),
                            is_manga_page=(is_low_text and has_imgs),
                            embedded_text=text,
                        )
                    )
                    rendered_count += 1

            if progress_cb and page_count > 0:
                progress_cb(min(70, int(10 + (page_num / page_count) * 60)))

        doc.close()
        is_illustrated = total_image_pages > 0 or len(page_images) > 0
        # Heuristic: manga/comic PDF if >= 60% of pages are image-heavy with little/no embedded text
        is_manga = (page_count >= 2 and low_text_image_pages >= max(2, int(page_count * 0.6))) or (
            "manga" in path.stem.lower() or "comic" in path.stem.lower() or "vol" in path.stem.lower() and low_text_image_pages > 0
        )
        for pi in page_images:
            if is_manga:
                pi.is_manga_page = True
        return sections, page_images, cover_path, page_count, is_illustrated, is_manga

    except ImportError:
        # Clean fallback to pypdf if PyMuPDF isn't available
        from pypdf import PdfReader
        reader = PdfReader(str(path))
        page_count = len(reader.pages)
        pages_dir = cache_dir / "pages"
        for idx, page in enumerate(reader.pages):
            page_num = idx + 1
            text = (page.extract_text() or "").strip()
            if text:
                hd = _detect_heading_in_text(text.splitlines()[0]) if text.splitlines() else None
                if hd:
                    cur_chapter = hd
                sections.append(ExtractedSection(chapter=cur_chapter, page_number=page_num, text=text))
            try:
                p_imgs = list(page.images)
            except Exception:
                p_imgs = []
            if p_imgs:
                total_image_pages += 1
                if len(text) < 120:
                    low_text_image_pages += 1
                pages_dir.mkdir(parents=True, exist_ok=True)
                out_img = pages_dir / f"page_{page_num:04d}.png"
                if not out_img.is_file():
                    out_img.write_bytes(p_imgs[0].data)
                if cover_path is None:
                    try:
                        with Image.open(out_img) as im:
                            cover_path = _save_cover_thumbnail(im, cache_dir / "cover.png")
                    except Exception:
                        pass
                page_images.append(
                    ExtractedPageImage(
                        page_number=page_num,
                        image_path=out_img,
                        page_hash=_hash_file_fast(out_img),
                        is_manga_page=(len(text) < 120),
                        embedded_text=text,
                    )
                )
        is_illustrated = total_image_pages > 0
        is_manga = page_count >= 2 and low_text_image_pages >= max(2, int(page_count * 0.6))
        return sections, page_images, cover_path, page_count, is_illustrated, is_manga


def _extract_manga_folder(
    folder: Path,
    cache_dir: Path,
    progress_cb: Optional[Callable[[int], None]] = None,
) -> Tuple[List[ExtractedPageImage], Optional[Path], int]:
    files = sorted(
        (p for p in folder.iterdir() if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS and p.name.lower() not in IGNORED_FILENAMES),
        key=lambda p: natural_sort_key(p.name),
    )
    page_images: List[ExtractedPageImage] = []
    cover_path: Optional[Path] = None
    total = len(files)
    for idx, img_file in enumerate(files, start=1):
        if cover_path is None:
            try:
                with Image.open(img_file) as im:
                    cover_path = _save_cover_thumbnail(im, cache_dir / "cover.png")
            except Exception:
                pass
        page_images.append(
            ExtractedPageImage(
                page_number=idx,
                image_path=img_file.resolve(),
                page_hash=_hash_file_fast(img_file),
                is_manga_page=True,
            )
        )
        if progress_cb and total > 0:
            progress_cb(min(60, int(10 + (idx / total) * 50)))
    return page_images, cover_path, total


def _extract_cbz(
    path: Path,
    cache_dir: Path,
    progress_cb: Optional[Callable[[int], None]] = None,
) -> Tuple[List[ExtractedPageImage], Optional[Path], int]:
    pages_dir = cache_dir / "pages"
    pages_dir.mkdir(parents=True, exist_ok=True)
    page_images: List[ExtractedPageImage] = []
    cover_path: Optional[Path] = None
    with zipfile.ZipFile(str(path), "r") as zf:
        entries = sorted(
            (n for n in zf.namelist() if not n.endswith("/") and Path(n).suffix.lower() in IMAGE_EXTENSIONS),
            key=natural_sort_key,
        )
        total = len(entries)
        for idx, name in enumerate(entries, start=1):
            ext = Path(name).suffix.lower()
            out_img = pages_dir / f"page_{idx:04d}{ext}"
            if not out_img.is_file():
                out_img.write_bytes(zf.read(name))
            if cover_path is None:
                try:
                    with Image.open(out_img) as im:
                        cover_path = _save_cover_thumbnail(im, cache_dir / "cover.png")
                except Exception:
                    pass
            page_images.append(
                ExtractedPageImage(
                    page_number=idx,
                    image_path=out_img,
                    page_hash=_hash_file_fast(out_img),
                    is_manga_page=True,
                )
            )
            if progress_cb and total > 0:
                progress_cb(min(60, int(10 + (idx / total) * 50)))
    return page_images, cover_path, len(page_images)


def extract_document(
    source_path: Path,
    cache_root: Path,
    title: Optional[str] = None,
    progress_cb: Optional[Callable[[int], None]] = None,
) -> ExtractedDocument:
    """Main unified entry point for extracting any supported book, document, or manga."""
    path = Path(source_path)
    if not path.exists():
        raise FileNotFoundError(f"Path not found: {path}")

    content_hash = compute_source_hash(path)
    cache_dir = cache_root / content_hash[:16]
    cache_dir.mkdir(parents=True, exist_ok=True)
    clean_title = (title or path.stem.replace("_", " ").replace("-", " ")).strip() or path.name

    if path.is_dir():
        if not is_manga_folder(path):
            raise ValueError(f"Folder has no supported image pages: {path.name}")
        pages, cover, count = _extract_manga_folder(path, cache_dir, progress_cb=progress_cb)
        return ExtractedDocument(
            title=clean_title,
            source_path=path.resolve(),
            content_hash=content_hash,
            file_format="manga_folder",
            doc_type="manga",
            page_count=count,
            is_illustrated=True,
            is_manga=True,
            cover_path=cover,
            sections=[],
            page_images=pages,
        )

    ext = path.suffix.lower()
    if ext not in SUPPORTED_FILE_EXTENSIONS:
        raise ValueError(f"Unsupported file format: {ext}")

    if ext == ".pdf":
        sections, pages, cover, count, is_ill, is_manga = _extract_pdf(path, cache_dir, progress_cb=progress_cb)
        doc_type = "manga" if is_manga else ("illustrated" if is_ill else "book")
        return ExtractedDocument(
            title=clean_title,
            source_path=path.resolve(),
            content_hash=content_hash,
            file_format="pdf",
            doc_type=doc_type,
            page_count=count,
            is_illustrated=is_ill,
            is_manga=is_manga,
            cover_path=cover,
            sections=sections,
            page_images=pages,
        )

    if ext == ".docx":
        sections, pages, cover, count = _extract_docx(path, cache_dir)
        is_ill = len(pages) > 0
        return ExtractedDocument(
            title=clean_title,
            source_path=path.resolve(),
            content_hash=content_hash,
            file_format="docx",
            doc_type="illustrated" if is_ill else "document",
            page_count=count,
            is_illustrated=is_ill,
            is_manga=False,
            cover_path=cover,
            sections=sections,
            page_images=pages,
        )

    if ext == ".doc":
        sections, count = _extract_doc_legacy(path)
        return ExtractedDocument(
            title=clean_title,
            source_path=path.resolve(),
            content_hash=content_hash,
            file_format="doc",
            doc_type="document",
            page_count=count,
            sections=sections,
        )

    if ext == ".cbz":
        pages, cover, count = _extract_cbz(path, cache_dir, progress_cb=progress_cb)
        return ExtractedDocument(
            title=clean_title,
            source_path=path.resolve(),
            content_hash=content_hash,
            file_format="cbz",
            doc_type="manga",
            page_count=count,
            is_illustrated=True,
            is_manga=True,
            cover_path=cover,
            sections=[],
            page_images=pages,
        )

    # .md / .markdown / .txt
    is_md = ext in (".md", ".markdown")
    sections, count = _extract_txt_or_md(path, is_md=is_md)
    return ExtractedDocument(
        title=clean_title,
        source_path=path.resolve(),
        content_hash=content_hash,
        file_format="md" if is_md else "txt",
        doc_type="book",
        page_count=count,
        sections=sections,
    )
