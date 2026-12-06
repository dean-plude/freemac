# SPDX-License-Identifier: GPL-3.0-or-later
"""The Mac apps Harbor offers: ones Ferry is known to run from their makers'
own Intel or universal downloads (see docs/ferry-compat.md).

Each entry says where the official download comes from. A "github" source
is the maker's own GitHub repository: Harbor asks GitHub's release API for
the newest release and takes the asset whose name matches "asset" (never an
Apple-silicon-only one), optionally only from releases whose tag matches
"tag". A "url" source is a fixed "latest" address on the maker's own site,
allowed only the hosts in "hosts". Downloads are refused from anywhere
else.

"bundle" is the app's folder name in ~/Applications; "bundle_match", when
given, also recognises a copy put there by hand under another name.
"version_key" names the Info.plist key that follows the release tags when
CFBundleShortVersionString doesn't. Categories are freedesktop names, as in
harbor.CATEGORIES.

The summaries and descriptions are freemac's own words. No app, icon or
other material of the makers is kept here; icons are fetched when Harbor
shows the app and, once it's installed, read from the app itself.
"""


def _app(ident, name, bundle, repo, asset, summary, description, categories, homepage, licence=None, **extra):
    entry = {"id": ident, "name": name, "bundle": bundle, "summary": summary,
             "description": description, "categories": categories, "homepage": homepage,
             "licence": licence, "source": {"github": repo, "asset": asset}}
    if "tag" in extra:
        entry["source"]["tag"] = extra.pop("tag")
    entry.update(extra)
    return entry


APPS = [
    _app("alacritty", "Alacritty", "Alacritty.app", "alacritty/alacritty", r"^Alacritty-v[\d.]+\.dmg$",
         "A fast terminal drawn on the graphics card",
         "Alacritty is a plain, quick terminal emulator written in Rust that draws its text with OpenGL. "
         "It is set up with a single configuration file rather than a preferences window.",
         ["System", "Development"], "https://alacritty.org", "Apache-2.0"),
    _app("alttab", "AltTab", "AltTab.app", "lwouis/alt-tab-macos", r"^AltTab-[\d.]+\.zip$",
         "Switch between windows, not just apps",
         "AltTab shows a panel of every open window while you hold Option and press Tab, and raises the one "
         "you let go on. It shows each window's app icon and can be tuned in its settings.",
         ["Utility"], "https://github.com/lwouis/alt-tab-macos", "GPL-3.0"),
    _app("anki", "Anki", "Anki.app", "ankitects/anki", r"^anki-[\d.]+-mac-intel-qt6\.dmg$",
         "Flashcards that come back when you're about to forget",
         "Anki helps you remember facts by showing each card again just before you would forget it. "
         "You make decks of your own cards, with text, pictures and sound, and study a little each day.",
         ["Education"], "https://apps.ankiweb.net", "AGPL-3.0-or-later"),
    _app("appflowy", "AppFlowy", "AppFlowy.app", "AppFlowy-IO/AppFlowy", r"^AppFlowy-[\d.]+-macos-x86_64\.dmg$",
         "Notes, docs and tables in one workspace",
         "AppFlowy keeps pages of notes and documents with tables, boards and calendars inside them, and "
         "exports them as Markdown or HTML. It works on your own computer without an account.",
         ["Office"], "https://appflowy.com", "AGPL-3.0"),
    _app("audacity", "Audacity", "Audacity.app", "audacity/audacity",
         r"^audacity-macOS-[\d.]+-(x86_64|universal)\.dmg$",
         "Record and edit sound",
         "Audacity records from a microphone and edits sound files: cut, copy, fade, change the speed and "
         "apply effects. It shows each track as a waveform you can select and play.",
         ["Audio", "AudioVideoEditing"], "https://www.audacityteam.org", "GPL-3.0"),
    _app("beekeeper-studio", "Beekeeper Studio", "Beekeeper Studio.app", "beekeeper-studio/beekeeper-studio",
         r"^Beekeeper-Studio-[\d.]+\.dmg$",
         "Browse and query databases",
         "Beekeeper Studio connects to SQLite, PostgreSQL, MySQL and other databases, lists their tables and "
         "lets you edit rows and run SQL in tabs. Some extra features are part of a paid edition.",
         ["Development"], "https://www.beekeeperstudio.io", "GPL-3.0"),
    _app("brave", "Brave", "Brave Browser.app", "brave/brave-browser", r"^Brave-Browser-x64\.dmg$",
         "A web browser built on Chromium",
         "Brave is a Chromium-based web browser that blocks ads and trackers by itself. It keeps itself up "
         "to date with its own updater.",
         ["Network", "WebBrowser"], "https://brave.com", "MPL-2.0"),
    _app("calibre", "calibre", "calibre.app", "kovidgoyal/calibre", r"^calibre-[\d.]+\.dmg$",
         "Organise, read and convert e-books",
         "calibre keeps a library of your e-books with their covers and details, converts them between "
         "formats and has its own e-book viewer and editor.",
         ["Office", "Education"], "https://calibre-ebook.com", "GPL-3.0"),
    _app("cardinal", "Cardinal", "Cardinal.app", "DISTRHO/Cardinal", r"^Cardinal-macOS-universal-[\d.]+\.pkg$",
         "A modular synthesizer with hundreds of modules",
         "Cardinal is a free modular synthesizer based on VCV Rack: you place modules such as oscillators, "
         "filters and sequencers in a rack and patch them together with virtual cables.",
         ["Audio", "AudioVideoEditing"], "https://cardinal.kx.studio", "GPL-3.0-or-later"),
    _app("clipy", "Clipy", "Clipy.app", "Clipy/Clipy", r"^Clipy_[\d.]+\.dmg$",
         "A clipboard history and snippets in the menu bar",
         "Clipy keeps what you copy and lists it in a menu in the menu bar, so you can paste something "
         "you copied earlier, and keeps snippets of text in folders for pasting again.",
         ["Utility"], "https://clipy-app.com", "MIT"),
    _app("codeedit", "CodeEdit", "CodeEdit.app", "CodeEditApp/CodeEdit", r"^CodeEdit\.dmg$",
         "A code editor made for the Mac",
         "CodeEdit is a young open-source code editor written in SwiftUI, with syntax colours, a minimap "
         "and a built-in terminal. Some of its panels are still being written by its makers.",
         ["Development", "IDE"], "https://www.codeedit.app", "MIT"),
    _app("coteditor", "CotEditor", "CotEditor.app", "coteditor/CotEditor", r"^CotEditor_[\d.]+\.dmg$",
         "A plain text editor",
         "CotEditor edits plain text and code with syntax colours, line numbers and many encodings. "
         "It is light and opens quickly.",
         ["Development", "Utility"], "https://coteditor.com", "Apache-2.0"),
    _app("darktable", "darktable", "darktable.app", "darktable-org/darktable", r"^darktable-[\d.]+-x86_64\.dmg$",
         "Develop and edit raw photos",
         "darktable organises your photos in a light table and develops camera raw files without changing "
         "the originals. Edits such as exposure, colour and vignetting are kept as a list you can undo at "
         "any time, and the result is exported as JPEG or other formats.",
         ["Graphics", "Photography"], "https://www.darktable.org", "GPL-3.0-or-later"),
    _app("db-browser-sqlite", "DB Browser for SQLite", "DB Browser for SQLite.app", "sqlitebrowser/sqlitebrowser",
         r"^DB\.Browser\.for\.SQLite-v[\d.]+\.dmg$",
         "Make, browse and edit SQLite databases",
         "DB Browser for SQLite opens a SQLite file as tables you can browse, filter and edit, runs SQL with "
         "highlighting, draws simple plots of the results and imports and exports CSV.",
         ["Development"], "https://sqlitebrowser.org", "MPL-2.0 OR GPL-3.0-or-later"),
    _app("dbeaver","DBeaver Community", "DBeaver.app", "dbeaver/dbeaver", r"^dbeaver-ce-[\d.]+-macos-x86_64\.dmg$",
         "A database tool for many kinds of database",
         "DBeaver connects to SQLite and most other databases, shows their tables and runs SQL queries. "
         "It brings its own Java runtime.",
         ["Development"], "https://dbeaver.io", "Apache-2.0"),
    _app("dosbox-staging", "DOSBox Staging", "DOSBox Staging.app", "dosbox-staging/dosbox-staging",
         r"^dosbox-staging-macOS-.*\.dmg$",
         "Run old DOS programs and games",
         "DOSBox Staging pretends to be an old DOS PC, with its graphics, sound and PC speaker, so programs "
         "and games written for DOS run again. You mount a folder as a drive and start them from its prompt.",
         ["Game", "System"], "https://www.dosbox-staging.org", "GPL-2.0-or-later"),
    _app("doublecmd", "Double Commander", "Double Commander.app", "doublecmd/doublecmd",
         r"^doublecmd-[\d.]+\.cocoa\.x86_64\.dmg$",
         "A two-pane file manager",
         "Double Commander shows two folders side by side so you can copy and move files between them with "
         "the keyboard. It has a built-in viewer, search and archive support.",
         ["Utility", "System"], "https://doublecmd.sourceforge.io", "GPL-2.0"),
    _app("espanso", "Espanso", "Espanso.app", "espanso/espanso", r"^Espanso-Mac-Universal\.dmg$",
         "Type a short code, get the full text",
         "Espanso replaces short codes you type with longer text, such as an address, a greeting or "
         "today's date, in any app. Replacements are written in a simple configuration file.",
         ["Utility"], "https://espanso.org", "GPL-3.0"),
    _app("fontforge", "FontForge", "FontForge.app", "fontforge/fontforge", r"^FontForge-.*\.dmg$",
         "Make and edit fonts",
         "FontForge draws and edits the letters of a font and saves it as OpenType, TrueType and other "
         "formats. It has an editor for each glyph and tools for spacing and kerning.",
         ["Graphics"], "https://fontforge.org", "GPL-3.0-or-later"),
    _app("freecad", "FreeCAD", "FreeCAD.app", "FreeCAD/FreeCAD", r"^FreeCAD_[\d.]+-conda-macOS-x86_64-py3\d+\.dmg$",
         "3D design for real-world objects",
         "FreeCAD models parts and assemblies from sketches and dimensions you can change later. It is used "
         "for mechanical design, 3D printing and architecture. It takes a while to start.",
         ["Graphics", "Engineering", "Science"], "https://www.freecad.org", "LGPL-2.1-or-later"),
    _app("gaphor", "Gaphor", "Gaphor.app", "gaphor/gaphor", r"^Gaphor-[\d.]+-intel\.dmg$",
         "Draw UML and SysML models",
         "Gaphor is a modelling tool for UML, SysML and other diagram languages. Its diagrams are kept in "
         "a model, so a change to a class shows wherever that class is drawn.",
         ["Development", "Graphics"], "https://gaphor.org", "Apache-2.0"),
    _app("gitup", "GitUp", "GitUp.app", "git-up/GitUp", r"^GitUp\.zip$",
         "See and change a Git repository's history",
         "GitUp draws a repository's whole history as a map that updates as you work. You can stage changes, "
         "commit, look at any commit's diff, and make, check out and move branches.",
         ["Development"], "https://gitup.co", "GPL-3.0"),
    _app("gnucash", "GnuCash", "Gnucash.app", "Gnucash/gnucash", r"^Gnucash-Intel-[\d.]+-\d+\.dmg$",
         "Accounting for your household or small business",
         "GnuCash keeps your accounts with double-entry bookkeeping: bank accounts, expenses, income and "
         "invoices. It makes reports and charts such as a balance sheet.",
         ["Office", "Finance"], "https://www.gnucash.org", "GPL-2.0-or-later"),
    _app("godot", "Godot Engine", "Godot.app", "godotengine/godot", r"^Godot_v[\d.]+-stable_macos\.universal\.zip$",
         "Make 2D and 3D games",
         "Godot is a game engine with its own editor for scenes, scripts and animations. Games are written "
         "in its GDScript language and can be played right in the editor.",
         ["Development", "Game"], "https://godotengine.org", "MIT"),
    _app("gramps", "Gramps", "Gramps.app", "gramps-project/gramps", r"^Gramps-Intel-[\d.]+-\d+\.dmg$",
         "Research your family history",
         "Gramps keeps the people, families, events and sources of your family tree, and draws charts such "
         "as pedigrees and fan charts. It reads and writes GEDCOM files from other genealogy programs.",
         ["Office", "Education"], "https://gramps-project.org", "GPL-2.0-or-later"),
    _app("hammerspoon", "Hammerspoon", "Hammerspoon.app", "Hammerspoon/hammerspoon", r"^Hammerspoon-[\d.]+\.zip$",
         "Automate the desktop with Lua",
         "Hammerspoon runs a Lua script of your own that can move windows, react to keys, show alerts and "
         "more. It suits people happy to write a little code.",
         ["Utility", "Development"], "https://www.hammerspoon.org", "MIT"),
    _app("handbrake", "HandBrake", "HandBrake.app", "HandBrake/HandBrake", r"^HandBrake-[\d.]+\.dmg$",
         "Convert videos to other formats",
         "HandBrake converts video files to formats such as MP4 with H.264, with presets for phones, the "
         "web and other devices. It can crop, resize and add subtitles on the way.",
         ["AudioVideo", "Video"], "https://handbrake.fr", "GPL-2.0"),
    _app("hexfiend", "Hex Fiend", "Hex Fiend.app", "HexFiend/HexFiend", r"^Hex_Fiend_[\d.]+\.dmg$",
         "Look inside any file, byte by byte",
         "Hex Fiend shows a file's bytes in hexadecimal and as text, and lets you change them. "
         "It copes with very large files.",
         ["Development", "Utility"], "https://hexfiend.com", "BSD-2-Clause"),
    _app("hydrogen", "Hydrogen", "Hydrogen.app", "hydrogen-music/hydrogen", r"^Hydrogen-[\d.]+\.dmg$",
         "A drum machine",
         "Hydrogen is a drum machine where you program beats in a pattern grid and arrange patterns into a "
         "song. It comes with drum kits and exports the result as a sound file.",
         ["Audio", "AudioVideoEditing"], "https://hydrogen-music.org", "GPL-2.0-or-later"),
    _app("ice", "Ice", "Ice.app", "jordanbaird/Ice", r"^Ice\.zip$",
         "Settings for the menu bar's icons",
         "Ice is a small menu bar app with settings for how menu bar icons are shown. On freemac its "
         "settings work, but it can't hide other apps' icons.",
         ["Utility"], "https://icemenubar.app", "GPL-3.0"),
    _app("iina", "IINA", "IINA.app", "iina/iina", r"^IINA\.v[\d.]+\.dmg$",
         "A video player",
         "IINA plays almost any video or music file, built on the mpv player. It has playlists, subtitles "
         "and picture adjustments.",
         ["AudioVideo", "Video"], "https://iina.io", "GPL-3.0"),
    _app("jabref", "JabRef", "JabRef.app", "JabRef/jabref", r"^JabRef-[\d.]+(-x86_64)?\.dmg$",
         "Manage references for your writing",
         "JabRef keeps a library of books and articles you cite and saves it as a BibTeX file for LaTeX. "
         "It fills in details from identifiers and previews each entry.",
         ["Office", "Education"], "https://www.jabref.org", "MIT"),
    _app("joplin", "Joplin", "Joplin.app", "laurent22/joplin", r"^Joplin-[\d.]+\.dmg$",
         "Notes and to-do lists in notebooks",
         "Joplin keeps notes written in Markdown, sorted into notebooks and tags, with search. Notes stay "
         "on your computer unless you set up its sync yourself.",
         ["Office"], "https://joplinapp.org", "AGPL-3.0-or-later"),
    _app("kanri", "Kanri", "Kanri.app", "kanriapp/kanri", r"^Kanri_[\d.]+_x64\.dmg$",
         "Kanban boards for your tasks",
         "Kanri keeps boards of cards in columns, such as To Do, Doing and Done, which you move as work "
         "goes on. Everything is kept on your own computer.",
         ["Office", "ProjectManagement"], "https://www.kanriapp.com"),
    _app("kap", "Kap", "Kap.app", "wulkano/Kap", r"^Kap-[\d.]+-x64\.dmg$",
         "Record the screen",
         "Kap records the whole screen or a part of it to a video, then lets you trim it and export it as "
         "MP4 or GIF. It lives in the menu bar.",
         ["AudioVideo", "Video", "Utility"], "https://getkap.co", "MIT"),
    _app("keepassxc", "KeePassXC", "KeePassXC.app", "keepassxreboot/keepassxc", r"^KeePassXC-[\d.]+-x86_64\.dmg$",
         "Keep your passwords in an encrypted file",
         "KeePassXC stores passwords and other secrets in a database file locked with a master password. "
         "It makes strong passwords and clears copied ones from the clipboard after a while.",
         ["Utility"], "https://keepassxc.org", "GPL-3.0"),
    _app("keka", "Keka", "Keka.app", "aonez/Keka", r"^Keka-[\d.]+\.dmg$",
         "Make and open zip, 7z and other archives",
         "Keka compresses files and folders into zip, 7z and other archive formats and extracts them again. "
         "Drop files on its window to start.",
         ["Utility"], "https://www.keka.io"),
    _app("kitty", "kitty", "kitty.app", "kovidgoyal/kitty", r"^kitty-[\d.]+\.dmg$",
         "A fast terminal with many features",
         "kitty is a terminal emulator that draws with the graphics card and supports tabs, split windows "
         "and images in the terminal. It is set up with a configuration file.",
         ["System", "Development"], "https://sw.kovidgoyal.net/kitty/", "GPL-3.0"),
    _app("lapce", "Lapce", "Lapce.app", "lapce/lapce", r"^Lapce-macos\.dmg$",
         "A code editor written in Rust",
         "Lapce is a quick code editor with syntax colours, a built-in terminal and plugins. "
         "It draws its whole window on the graphics card.",
         ["Development", "IDE"], "https://lap.dev/lapce/", "Apache-2.0"),
    _app("lmms", "LMMS", "LMMS.app", "LMMS/lmms", r"^lmms-[\d.]+-mac[\d.]+\.dmg$",
         "Make music on your computer",
         "LMMS is a music studio with a song editor, a piano roll, built-in synthesizers and sample "
         "playback. It comes with demo songs to learn from.",
         ["Audio", "AudioVideoEditing"], "https://lmms.io", "GPL-2.0-or-later"),
    _app("localsend", "LocalSend", "LocalSend.app", "localsend/localsend", r"^LocalSend-[\d.]+\.dmg$",
         "Share files with nearby devices",
         "LocalSend sends files and messages to phones and computers on the same network without the "
         "internet. The other device needs LocalSend too.",
         ["Network", "Utility"], "https://localsend.org", "Apache-2.0"),
    _app("logisim-evolution", "Logisim-evolution", "Logisim-evolution.app", "logisim-evolution/logisim-evolution",
         r"^logisim-evolution-[\d.]+-x86_64\.dmg$",
         "Design and simulate digital circuits",
         "Logisim-evolution lets you build logic circuits from gates, wires and larger parts and watch them "
         "work as you change their inputs. It is widely used for teaching.",
         ["Education", "Science"], "https://github.com/logisim-evolution/logisim-evolution", "GPL-3.0"),
    _app("logseq", "Logseq", "Logseq.app", "logseq/logseq", r"^Logseq-darwin-x64-[\d.]+\.dmg$",
         "An outliner for notes and journals",
         "Logseq keeps a daily journal and pages of notes as nested bullet points that link to each other. "
         "Notes are plain Markdown files in a folder you choose.",
         ["Office"], "https://logseq.com", "AGPL-3.0"),
    _app("losslesscut", "LosslessCut", "LosslessCut.app", "mifi/lossless-cut", r"^LosslessCut-mac-x64\.dmg$",
         "Cut videos without re-encoding",
         "LosslessCut trims and splits video and sound files without converting them, so it is quick and "
         "keeps the original quality. It brings its own copy of FFmpeg.",
         ["AudioVideo", "AudioVideoEditing", "Video"], "https://mifi.no/losslesscut/", "GPL-2.0"),
    _app("maccy", "Maccy", "Maccy.app", "p0deje/Maccy", r"^Maccy\.app\.zip$",
         "Clipboard history",
         "Maccy remembers what you copy and shows the list from a shortcut, with search. "
         "Pick an earlier item to copy it again.",
         ["Utility"], "https://maccy.app", "MIT"),
    _app("macdown", "MacDown", "MacDown.app", "MacDownApp/macdown", r"^MacDown\.app\.zip$",
         "A Markdown editor with a live preview",
         "MacDown shows your Markdown on the left and the formatted page on the right as you type. "
         "It exports to HTML and PDF.",
         ["Office", "Development"], "https://macdown.uranusjr.com", "MIT"),
    _app("macpass", "MacPass", "MacPass.app", "MacPass/MacPass", r"^MacPass-[\d.]+\.zip$",
         "Keep your passwords in a KeePass database",
         "MacPass keeps passwords, usernames and notes in an encrypted KeePass file that other KeePass "
         "apps can open. It makes strong passwords and copies them for you.",
         ["Utility"], "https://macpassapp.org", "GPL-3.0"),
    _app("macvim", "MacVim", "MacVim.app", "macvim-dev/macvim", r"^MacVim\.dmg$",
         "The Vim text editor in a window of its own",
         "MacVim is Vim, the keyboard-driven text editor, with its own windows, menus and tabs. "
         "Your usual Vim settings and plugins work in it.",
         ["Development", "Utility"], "https://macvim.org", "Vim", version_key="CFBundleVersion"),
    _app("meshlab", "MeshLab", "MeshLab.app", "cnr-isti-vclab/meshlab", r"^MeshLab[\d.]+-macos_x86_64\.dmg$",
         "Clean up and convert 3D meshes",
         "MeshLab opens 3D scans and models, smooths, repairs and simplifies them with its many filters, "
         "and saves them as STL, PLY, OBJ and other formats.",
         ["Graphics", "Science"], "https://www.meshlab.net", "GPL-3.0",
         bundle_match=r"^MeshLab[\d.]*\.app$"),
    _app("mgba", "mGBA", "mGBA.app", "mgba-emu/mgba", r"^mGBA-[\d.]+-macos\.dmg$",
         "A Game Boy Advance emulator",
         "mGBA plays Game Boy, Game Boy Color and Game Boy Advance games from files you own, "
         "with sound, save states and controller support.",
         ["Game"], "https://mgba.io", "MPL-2.0"),
    _app("mos", "Mos", "Mos.app", "Caldis/Mos", r"^Mos\.Versions\.[\d.-]+\.dmg$",
         "Smooth scrolling for a mouse wheel",
         "Mos makes a mouse wheel scroll smoothly instead of in steps, in every app. Apps that should "
         "keep the usual scrolling can be listed as exceptions.",
         ["Utility"], "https://mos.caldis.me"),
    _app("mumble", "Mumble", "Mumble.app", "mumble-voip/mumble", r"^mumble_client-[\d.]+\.x64\.dmg$",
         "Voice chat with low delay",
         "Mumble is a voice chat program for groups, often used while gaming. You join a server and talk "
         "in its channels; a wizard sets up your microphone first.",
         ["Network", "Chat", "Audio"], "https://www.mumble.info", "BSD-3-Clause"),
    _app("musescore", "MuseScore Studio", "MuseScore 4.app", "musescore/MuseScore", r"^MuseScore-Studio-[\d.]+\.dmg$",
         "Write sheet music",
         "MuseScore Studio lets you write music in standard notation, play it back with realistic sounds "
         "and print or export the score.",
         ["Audio", "AudioVideoEditing", "Education"], "https://musescore.org", "GPL-3.0",
         bundle_match=r"^MuseScore( Studio)?( \d+)?\.app$"),
    _app("natron", "Natron", "Natron.app", "NatronGitHub/Natron", r"^Natron-[\d.]+-macOS12-x86_64\.dmg$",
         "Composite video with nodes",
         "Natron builds visual effects by joining nodes: read images or video, key, blur, colour-correct "
         "and merge them, look at the result in its viewer and render it to files.",
         ["Graphics", "Video", "AudioVideoEditing"], "https://natrongithub.github.io", "GPL-2.0-or-later"),
    _app("netnewswire", "NetNewsWire", "NetNewsWire.app", "Ranchero-Software/NetNewsWire", r"^NetNewsWire[\d.]+\.zip$",
         "Read news from websites' feeds",
         "NetNewsWire follows the RSS and Atom feeds of sites and blogs you choose and shows new articles in "
         "one list. Feeds are kept on your computer.",
         ["Network", "News"], "https://netnewswire.com", "MIT", tag=r"^mac-"),
    _app("obs-studio", "OBS Studio", "OBS.app", "obsproject/obs-studio", r"^OBS-Studio-[\d.]+-macOS-Intel\.dmg$",
         "Record and stream video",
         "OBS Studio records and live-streams the screen, windows, cameras and sound, mixed into scenes you "
         "set up yourself.",
         ["AudioVideo", "Video"], "https://obsproject.com", "GPL-2.0-or-later"),
    _app("obsidian", "Obsidian", "Obsidian.app", "obsidianmd/obsidian-releases", r"^Obsidian-[\d.]+\.dmg$",
         "Notes in plain Markdown files, linked together",
         "Obsidian keeps notes as Markdown files in a folder on your computer and lets you link them and see "
         "the links as a graph. It is free to use but not open source.",
         ["Office"], "https://obsidian.md", "Proprietary (free to use)"),
    _app("ollama", "Ollama", "Ollama.app", "ollama/ollama", r"^Ollama-darwin\.zip$",
         "Run AI language models on your own computer",
         "Ollama downloads open language models and runs them on this computer, with a chat window and a "
         "command-line tool. Large models need a lot of memory and run slowly without a suitable graphics card.",
         ["Development", "Utility"], "https://ollama.com", "MIT"),
    _app("openshot", "OpenShot", "OpenShot Video Editor.app", "OpenShot/openshot-qt", r"^OpenShot-v[\d.]+-x86_64\.dmg$",
         "A simple video editor",
         "OpenShot puts clips, music and pictures on a timeline, trims them and adds titles and transitions, "
         "then exports the finished video.",
         ["AudioVideo", "AudioVideoEditing", "Video"], "https://www.openshot.org", "GPL-3.0"),
    _app("orcaslicer", "OrcaSlicer", "OrcaSlicer.app", "SoftFever/OrcaSlicer", r"^OrcaSlicer_Mac_universal_V[\d.]+\.dmg$",
         "Prepare models for a 3D printer",
         "OrcaSlicer turns 3D models into G-code for your printer, with profiles for many printers and "
         "materials and a layer-by-layer preview.",
         ["Graphics", "Engineering"], "https://github.com/SoftFever/OrcaSlicer", "AGPL-3.0"),
    _app("pdfsam", "PDFsam Basic", "PDFsam Basic.app", "torakiki/pdfsam", r"^pdfsam-basic-[\d.]+-macos-x64\.dmg$",
         "Split, merge and rotate PDF files",
         "PDFsam Basic joins PDF files into one, splits a file by pages, bookmarks or size, mixes pages "
         "from two files, extracts pages and rotates them, all on your own computer.",
         ["Office", "Utility"], "https://pdfsam.org", "AGPL-3.0"),
    _app("pinta", "Pinta", "Pinta.app", "PintaProject/Pinta", r"^Pinta.*x86_64\.dmg$",
         "A simple paint program",
         "Pinta is an easy drawing and photo editing program with layers, brushes, shapes, text and "
         "adjustments, and unlimited undo.",
         ["Graphics"], "https://www.pinta-project.com", "MIT"),
    _app("pixelorama", "Pixelorama", "Pixelorama.app", "Orama-Interactive/Pixelorama", r"^Pixelorama-Mac\.dmg$",
         "Draw pixel art and animations",
         "Pixelorama is a pixel-art editor with layers, animation frames, onion skinning and tile modes. "
         "It exports PNG pictures, sprite sheets and GIFs.",
         ["Graphics"], "https://orama-interactive.itch.io/pixelorama", "MIT"),
    _app("processing", "Processing", "Processing.app", "processing/processing4", r"^processing-[\d.]+-macos-x64\.dmg$",
         "Learn to code by drawing",
         "Processing is a small coding environment for drawings, animations and interactive pieces. "
         "Each sketch runs with one click and many examples come with it.",
         ["Development", "Education", "Graphics"], "https://processing.org"),
    _app("rectangle", "Rectangle", "Rectangle.app", "rxhanson/Rectangle", r"^Rectangle[\d.]+\.dmg$",
         "Move windows to halves and corners with the keyboard",
         "Rectangle snaps the front window to a half, a third or a corner of the screen with keyboard "
         "shortcuts you can change.",
         ["Utility"], "https://rectangleapp.com", "MIT"),
    _app("sequel-ace", "Sequel Ace", "Sequel Ace.app", "Sequel-Ace/Sequel-Ace", r"^Sequel-Ace-[\d.]+\.zip$",
         "Work with MySQL and MariaDB databases",
         "Sequel Ace connects to MySQL and MariaDB servers, shows tables and their structure, and runs "
         "queries with the results in a table.",
         ["Development"], "https://sequel-ace.com", "MIT"),
    _app("shotcut", "Shotcut", "Shotcut.app", "mltframework/shotcut", r"^shotcut-macos-[\d.]+\.dmg$",
         "Edit videos on a timeline",
         "Shotcut is a video editor with a multi-track timeline, many filters and effects, and export to "
         "most formats.",
         ["AudioVideo", "AudioVideoEditing", "Video"], "https://shotcut.org", "GPL-3.0-or-later"),
    _app("sioyek", "Sioyek", "sioyek.app", "ahrm/sioyek", r"^sioyek-release-mac\.zip$",
         "A PDF reader for papers and textbooks",
         "Sioyek is a PDF reader made for technical reading, with quick search, bookmarks, a table of "
         "contents and many keyboard commands.",
         ["Office", "Education"], "https://sioyek.info", "GPL-3.0"),
    _app("stats", "Stats", "Stats.app", "exelban/stats", r"^Stats\.dmg$",
         "System monitor in the menu bar",
         "Stats shows processor, memory, disk and network use in the menu bar, with more detail when you "
         "click each one.",
         ["Utility", "System"], "https://github.com/exelban/stats", "MIT"),
    _app("stellarium", "Stellarium", "Stellarium.app", "Stellarium/stellarium", r"^Stellarium-[\d.]+-qt6-macOS\.zip$",
         "A planetarium on your computer",
         "Stellarium shows the night sky as it looks from anywhere on Earth at any time, with stars, "
         "planets and constellations. Search for an object to fly to it.",
         ["Education", "Science"], "https://stellarium.org", "GPL-2.0-or-later"),
    _app("supercollider", "SuperCollider", "SuperCollider.app", "supercollider/supercollider",
         r"^SuperCollider-[\d.]+-macOS-universal\.dmg$",
         "Make sound and music with code",
         "SuperCollider is a programming language and sound server for synthesis and algorithmic music, "
         "with its own editor and help browser.",
         ["Audio", "Development"], "https://supercollider.github.io", "GPL-3.0-or-later"),
    _app("surge-xt", "Surge XT", "Surge XT.app", "surge-synthesizer/releases-xt", r"^surge-xt-macOS-[\d.]+\.dmg$",
         "A synthesizer with hundreds of sounds",
         "Surge XT is a software synthesizer with many presets and deep sound design. It runs on its own "
         "with an on-screen keyboard or a MIDI keyboard.",
         ["Audio", "AudioVideoEditing"], "https://surge-synthesizer.github.io", "GPL-3.0"),
    _app("syncthing", "Syncthing", "Syncthing.app", "syncthing/syncthing-macos", r"^Syncthing-[\d.-]+\.dmg$",
         "Keep folders in sync between your devices",
         "Syncthing copies changes in chosen folders between your own computers directly, without a cloud "
         "service. This version sits in the menu bar and runs Syncthing for you.",
         ["Network", "Utility"], "https://syncthing.net", "MPL-2.0"),
    _app("textmate", "TextMate", "TextMate.app", "textmate/textmate", r"^TextMate_[\d.]+\.tbz$",
         "A text editor with bundles for many languages",
         "TextMate edits text and code with syntax colours and commands for many languages, "
         "grouped in bundles you can extend.",
         ["Development", "Utility"], "https://macromates.com", "GPL-3.0"),
    _app("tiled", "Tiled", "Tiled.app", "mapeditor/tiled", r"^Tiled-[\d.]+_macOS-1[3-9]\+\.zip$",
         "Make maps for 2D games",
         "Tiled builds tile maps for games from tilesets, in layers, with objects and properties, and saves "
         "them in formats game engines read.",
         ["Development", "Graphics", "Game"], "https://www.mapeditor.org", "GPL-2.0-or-later"),
    _app("transmission", "Transmission", "Transmission.app", "transmission/transmission", r"^Transmission-[\d.]+\.dmg$",
         "Download and share with BitTorrent",
         "Transmission is a simple BitTorrent client: open a torrent file or link, and it downloads and "
         "shares it. Only share files you have the right to share.",
         ["Network"], "https://transmissionbt.com", "GPL-2.0-or-later"),
    _app("cura", "UltiMaker Cura", "UltiMaker Cura.app", "Ultimaker/Cura", r"^UltiMaker-Cura-[\d.]+-macos-X64\.dmg$",
         "Prepare models for a 3D printer",
         "Cura slices 3D models into G-code for a 3D printer, with ready settings for many printers and a "
         "layer preview.",
         ["Graphics", "Engineering"], "https://ultimaker.com/software/ultimaker-cura/", "LGPL-3.0"),
    _app("utm", "UTM", "UTM.app", "utmapp/UTM", r"^UTM\.dmg$",
         "Run other operating systems in a window",
         "UTM makes and runs virtual machines with QEMU, so another operating system runs in a window. "
         "A wizard sets each one up.",
         ["System"], "https://mac.getutm.app", "Apache-2.0"),
    _app("uvtools", "UVtools", "UVtools.app", "sn4k3/UVtools", r"^UVtools_osx-x64_v[\d.]+\.zip$",
         "View and fix resin 3D-print files",
         "UVtools opens the sliced files of resin 3D printers layer by layer and repairs or changes them, "
         "for example to mirror or resize a print.",
         ["Graphics", "Engineering"], "https://github.com/sn4k3/UVtools", "AGPL-3.0"),
    _app("vienna", "Vienna", "Vienna.app", "ViennaRSS/vienna-rss", r"^Vienna[\d.]+\.dmg$",
         "Read the news from sites' RSS and Atom feeds",
         "Vienna gathers the articles of the feeds you subscribe to, keeps them on your computer and shows "
         "them in folders, with search, smart folders and flags.",
         ["Network", "News"], "https://www.vienna-rss.com", "Apache-2.0"),
    _app("vscodium", "VSCodium", "VSCodium.app", "VSCodium/vscodium", r"^VSCodium-darwin-x64-[\d.]+\.zip$",
         "Visual Studio Code without Microsoft's telemetry",
         "VSCodium is the open-source code of Visual Studio Code built without Microsoft's branding and "
         "tracking. It has a terminal, Git, and extensions from Open VSX.",
         ["Development", "IDE"], "https://vscodium.com", "MIT"),
    _app("wezterm", "WezTerm", "WezTerm.app", "wez/wezterm", r"^WezTerm-macos-[\w.-]+\.zip$",
         "A terminal with tabs, panes and its own multiplexer",
         "WezTerm is a terminal emulator with tabs, split panes and good font support, set up with a Lua "
         "configuration file.",
         ["System", "Development"], "https://wezfurlong.org/wezterm/", "MIT"),
    _app("zed", "Zed", "Zed.app", "zed-industries/zed", r"^Zed-x86_64\.dmg$",
         "A fast code editor",
         "Zed is a code editor written in Rust that draws its own interface on the graphics card, "
         "with syntax colours, a project panel and language servers.",
         ["Development", "IDE"], "https://zed.dev", "GPL-3.0-or-later"),
    _app("zettlr", "Zettlr", "Zettlr.app", "Zettlr/Zettlr", r"^Zettlr-[\d.]+-x64\.dmg$",
         "A Markdown editor for writing and research",
         "Zettlr is a writing app for Markdown files with citations, a file tree and export to HTML, PDF "
         "and Word through Pandoc.",
         ["Office"], "https://www.zettlr.com", "GPL-3.0"),
]
