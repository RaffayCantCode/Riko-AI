"""Offline tests for multi-format extraction, manga folders/CBZ, live BookWatcher,
vision capability honesty, cover thumbnails, and gradual reading RAG."""
import io
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from PIL import Image

from brain.book_watcher import BookWatcher
from brain.doc_extractor import extract_document, natural_sort_key
from brain.knowledge_store import KnowledgeStore
from brain.vision_pipeline import is_vision_model_name


def _make_png_bytes(color=(210, 110, 80), size=(64, 96)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, color).save(buf, format="PNG")
    return buf.getvalue()


def _make_sample_docx(path: Path) -> None:
    xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        "<w:body>"
        '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Chapter 1: Starlight</w:t></w:r></w:p>'
        "<w:p><w:r><w:t>Riko found a mysterious lantern glowing on the hill.</w:t></w:r></w:p>"
        "<w:tbl>"
        "<w:tr><w:tc><w:p><w:r><w:t>Item</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Power</w:t></w:r></w:p></w:tc></w:tr>"
        "<w:tr><w:tc><w:p><w:r><w:t>Lantern</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Warmth</w:t></w:r></w:p></w:tc></w:tr>"
        "</w:tbl>"
        "</w:body></w:document>"
    )
    with zipfile.ZipFile(str(path), "w") as zf:
        zf.writestr("word/document.xml", xml)
        zf.writestr("word/media/image1.png", _make_png_bytes((90, 140, 190), (160, 220)))


def _make_sample_pdf(path: Path) -> None:
    import pymupdf
    doc = pymupdf.open()
    page = doc.new_page()
    page.insert_text((72, 72), "Chapter 1: The Cozy Valley\n\nA small fox visited the cottage at dusk.")
    doc.save(str(path))
    doc.close()


class BooksAndVisionTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        root = Path(self._tmp.name)
        self.books_dir = root / "books"
        self.cache_dir = root / "cache"
        self.db_path = root / "knowledge.db"
        self.kb = KnowledgeStore(db_path=self.db_path, books_dir=self.books_dir, cache_dir=self.cache_dir)

    def test_docx_headings_tables_images_and_cover(self):
        docx_path = self.books_dir / "lantern_guide.docx"
        _make_sample_docx(docx_path)
        res = self.kb.ingest_file(docx_path, copy_to_books_dir=False)
        self.assertEqual(res["file_format"], "docx")
        self.assertEqual(res["doc_type"], "illustrated")
        self.assertTrue(Path(res["cover_path"]).is_file())
        # Advance reading so passages become searchable
        self.kb.advance_reading(res["doc_id"], pages=10)
        hits = self.kb.search("Lantern Warmth")
        self.assertTrue(len(hits) >= 1)
        self.assertTrue(any("Chapter 1: Starlight" in h["chapter"] or "| Item | Power |" in h["content"] for h in hits))

    def test_pdf_markdown_txt_and_legacy_doc(self):
        pdf_path = self.books_dir / "valley.pdf"
        _make_sample_pdf(pdf_path)
        md_path = self.books_dir / "notes.md"
        md_path.write_text("# Chapter One\n\nDragonflies shimmered over the pond.\n", encoding="utf-8")
        doc_path = self.books_dir / "legacy.doc"
        doc_path.write_bytes(b"\xD0\xCF\x11\xE0" + "Chapter 1\nOld cozy recipes for honey tea and scones.".encode("utf-16le"))

        r_pdf = self.kb.ingest_file(pdf_path, copy_to_books_dir=False)
        r_md = self.kb.ingest_file(md_path, copy_to_books_dir=False)
        r_doc = self.kb.ingest_file(doc_path, copy_to_books_dir=False)

        self.assertEqual(r_pdf["file_format"], "pdf")
        self.assertTrue(Path(r_pdf["cover_path"]).is_file())
        self.assertEqual(r_md["file_format"], "md")
        self.assertEqual(r_doc["file_format"], "doc")

        # Unread books must NOT leak spoilers before Riko reads them
        self.assertEqual(self.kb.search("Dragonflies"), [])
        self.kb.advance_reading(r_md["doc_id"], pages=5)
        self.assertTrue(len(self.kb.search("Dragonflies")) >= 1)

    def test_manga_folder_natural_order_and_cbz(self):
        manga_dir = self.books_dir / "Cozy Manga Ch1"
        manga_dir.mkdir(parents=True)
        for num in (10, 2, 1):
            (manga_dir / f"page_{num}.png").write_bytes(_make_png_bytes((50 + num * 10, 90, 130)))

        extracted = extract_document(manga_dir, self.cache_dir)
        self.assertTrue(extracted.is_manga)
        self.assertEqual(extracted.doc_type, "manga")
        self.assertEqual([p.image_path.name for p in extracted.page_images], ["page_1.png", "page_2.png", "page_10.png"])
        self.assertTrue(extracted.cover_path and extracted.cover_path.is_file())

        cbz_path = self.books_dir / "MiniComic.cbz"
        with zipfile.ZipFile(str(cbz_path), "w") as zf:
            zf.writestr("02.png", _make_png_bytes((120, 80, 90)))
            zf.writestr("01.png", _make_png_bytes((80, 120, 90)))
        r_cbz = self.kb.ingest_file(cbz_path, copy_to_books_dir=False)
        self.assertEqual(r_cbz["doc_type"], "manga")
        self.assertEqual(r_cbz["page_count"], 2)

    async def test_book_watcher_delivery_rename_duplicate_delete(self):
        watcher = BookWatcher(
            kb=self.kb,
            get_ollama_url=lambda: "http://127.0.0.1:11439",
            get_active_model=lambda: "llama3.2:3b",
            get_vision_model=lambda: "",
            poll_interval=0.1,
        )
        book_a = self.books_dir / "forest_tales.txt"
        book_a.write_text("Chapter 1\nThe owl brewed cinnamon tea every autumn.", encoding="utf-8")

        added = await watcher.scan_once(emit_deliveries=True)
        self.assertEqual(len(added), 1)
        deliveries = watcher.pop_deliveries()
        self.assertEqual(len(deliveries), 1)
        self.assertEqual(deliveries[0]["title"], "forest tales")

        # Advance reading progress, then rename file -> progress MUST be preserved!
        doc_id = added[0]["doc_id"]
        self.kb.advance_reading(doc_id, pages=1)
        renamed = self.books_dir / "autumn_owl_tales.txt"
        book_a.rename(renamed)
        await watcher.scan_once(emit_deliveries=True)
        docs = self.kb.list_documents()
        self.assertEqual(len(docs), 1)
        self.assertEqual(docs[0]["title"], "autumn owl tales")
        self.assertGreater(docs[0]["chunks_read"], 0)

        # Duplicate copy -> skipped without creating 2nd bookshelf entry!
        dup = self.books_dir / "autumn_owl_tales_copy.txt"
        dup.write_bytes(renamed.read_bytes())
        await watcher.scan_once(emit_deliveries=True)
        self.assertEqual(len(self.kb.list_documents()), 1)

        # Delete source files -> cleanly removed from bookshelf!
        renamed.unlink()
        dup.unlink()
        await watcher.scan_once(emit_deliveries=True)
        self.assertEqual(len(self.kb.list_documents()), 0)

    def test_honest_vision_model_detection(self):
        self.assertFalse(is_vision_model_name("llama3.2:3b"))
        self.assertFalse(is_vision_model_name("qwen2.5:3b"))
        self.assertTrue(is_vision_model_name("qwen2.5vl:3b"))
        self.assertTrue(is_vision_model_name("llama3.2-vision:latest"))
        self.assertTrue(is_vision_model_name("moondream"))
        self.assertEqual(sorted(["p10.png", "p2.png", "p1.png"], key=natural_sort_key), ["p1.png", "p2.png", "p10.png"])
