# HandMap

Hand-drawn mind maps for macOS, in the style of a Notability page: a dotted sheet, a small oval in the
middle, thin ink branches, red notes and wavy underlines, `}` braces and `→` chains.

You can build a map two ways, and they stay in sync:

- **On the canvas**: click a node, press **+** to grow a branch, double-click to type.
- **As an outline**: type an indented list on the left; the map redraws as you type.
  This is also the format an AI assistant can write for you from a chat.

![Example map](docs/example.png)

## Download

1. Download `HandMap-macOS.zip` from [Releases](https://github.com/d11nn/handmap/releases) and unzip it.
2. Move `HandMap.app` to Applications.
3. The app is not notarized by Apple, so the first time, right-click it and choose **Open**
   (or run `xattr -dr com.apple.quarantine /Applications/HandMap.app`).

Requires macOS 12 or later, Apple silicon or Intel.

`handmap.html` on the same release page is the same editor as a single web page; it runs in any browser.

## Using the canvas

| Do this | To get |
|---|---|
| Click **EOS** (the centre), press the left or right **+** | a new main branch on that side |
| Click a branch, press its **+** (or **Tab**) | a child branch |
| New branches from the canvas | are named `text` and stay selected; press **Enter** to rename |
| **Shift+Enter** on a selected branch | a sibling branch |
| **Shift+→ / Shift+←** | on the centre: a new main branch on that side; on a branch: a child, when the arrow points away from the centre |
| Double-click a node (or **Enter** / **F2** when selected) | type its text in place; **Enter** to finish, **Tab** to finish and add a child |
| Type a mark on a selected node: **!** **~** **+** **@** (or **>**) **-** **`** **}** | toggle red text, wavy underline, bigger; add a side note (**@** adds one named `text` and selects it), an arrow, code font, a `}` summary |
| The small toolbar above a selected node | the same marks; **⋯** shows add sibling, image, switch side, move up / down, delete |
| **Delete** | remove the branch and everything under it |
| **← / →** | move to the parent (toward the centre) or a child (away from it); from the centre, to a main branch on that side |
| **↑ / ↓** | move to the sibling above / below |
| **↑** on a node with a side note, or click the note | select the note: **Enter** edits it, **Delete** removes it, **↓** goes back to the node |
| **⌘Z** (canvas focused) | undo the last canvas change |
| Drag with the **right mouse button** (or middle button, or hold **Space** and drag) | move around the whole canvas |
| Pinch, or **⌘ + scroll wheel** | zoom in / out around the pointer; **−** / **符合** / **+** zoom around the middle |

Images: use the **圖片** button, paste an image (into the outline, or with a branch selected on the map, **⌘V** adds it under that branch), or drag one onto the outline. Large photos are scaled to 1600 px.

## Outline syntax

```text
# EOS                                   centre text
title: Lab 4 MP3 播放器                  small caption, bottom right

lab4_package                            a main branch (no indent)
  libmad：把 mp3 解壓縮回 PCM              two spaces = one level down
  alsa-utils：像 `aplay`  >> 把 WAV 送給 ALSA   `code` font, red side note after >>
  } +compile seq                        brace: close the siblings above into a summary (+ = bigger)
    zlib -> libid3tag -> libmad -> madplay      hand-drawn arrow chain
  !scp -O                               ! red text
  ~為何要有順序                            ~ red wavy underline under the key (text before ：)
  ![板子照片](img:ab12cd)                 image node (inserted for you by the 圖片 button)
<報告與 Git                              < or > forces a main branch to the left or right
// a comment line, not drawn
```

## Files and export

| | |
|---|---|
| **Save / Open** (`⌘S`, `⌘O`) | `.handmap` file: the outline plus its images, in one JSON file |
| **PNG** (`⌘E`) | full-size image, good for importing into Notability or GoodNotes |
| **PDF** (`⇧⌘E`) | vector PDF in the app (sharp at any zoom); an image PDF in the web version |
| **SVG** | vector image |
| **Excalidraw** | copy and press `⌘V` on excalidraw.com, or save a `.excalidraw` file; every line and word becomes an object you can move |

## Fonts

Choose 手札體 (Hannotate TC), 翩翩體 (HanziPen TC) or 霞鶩文楷 (LXGW WenKai TC).
手札體 and 翩翩體 come with macOS as optional downloads (install them from Font Book if missing).
Safari's engine normally refuses such fonts, so the app reads the installed face from your Mac at launch and
hands it to the page; no font files are bundled with HandMap. 霞鶩文楷 loads from Google Fonts.

## Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```bash
./scripts/build.sh
```

This writes `build/HandMap.app` (universal), `build/HandMap-macOS.zip` and `build/handmap.html`.
`scripts/make_icon.sh` rebuilds the app icon from `macos/icon/icon.svg` (needs Google Chrome).
Pushing a tag such as `v0.1.0` runs `.github/workflows/release.yml`, which builds the app and attaches it to a release.

Quick check that the app renders and exports:

```bash
HANDMAP_SELFTEST_PDF=/tmp/handmap-test.pdf build/HandMap.app/Contents/MacOS/HandMap
```

## Layout

```
web/editor.html      the whole editor (parser, layout, renderer, canvas editing, exports)
macos/main.swift     native window, menus, save panels, vector PDF, local fonts
macos/Info.plist     app bundle info and the .handmap document type
examples/            the example outline shown on first launch
scripts/             build, icon and page assembly
```
