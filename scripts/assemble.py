"""Insert the example outline into the editor and optionally wrap it as a full HTML document.

usage: assemble.py editor.html sample.txt out.html [--full]
"""
import html, sys

editor, sample, out = sys.argv[1:4]
page = open(editor, encoding="utf-8").read()
text = open(sample, encoding="utf-8").read().strip()
if "</script" in text.lower():
    sys.exit("sample must not contain </script")
page = page.replace("__SAMPLE__", text)
if "--full" in sys.argv:
    page = ('<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"></head><body>'
            + page + "</body></html>")
open(out, "w", encoding="utf-8").write(page)
