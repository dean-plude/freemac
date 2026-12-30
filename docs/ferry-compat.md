# Ferry: which Mac apps run

This page says which real Mac apps run under Ferry, how far each gets, and
what is still missing. **None of these apps is in this repository**: they
are downloaded and tried by hand, and only what happened is written down
here. Ferry's own tests (`make check`) use programs and nibs written for
Ferry.

Last updated: 2026-12-04, at freemac 1.320. Each row gives
what was seen when that app last ran, in the release named in the "Since"
column; the apps were **not all run again** for this update. The facts come
from `docs/ferry-gui.md`, `docs/ROADMAP.md`, `docs/ferry-notes/` and the
pull request that brought each app in. Most runs were made on a test
machine with no internet access and, until freemac 1.288, no OpenGL driver,
so the "not tried" notes below are mostly about those two things.

## Summary

- **69 apps from their official Intel or universal Mac downloads** have been
  run, unchanged, as a user would get them. One, Roblox, gets as far as its
  sign-in screen and was not taken further (see its row). **The other 68 do
  their main job**: they open, and the things listed for them below were done in them
  (open a file, edit, save, play, record, render and so on). Four of them
  were only a limited test (Firefox, Pearcleaner, Loop and
  MonitorControl; see their rows). PDFsam, a limited test at first, was
  tested fully in 1.362. Blender, the one that only got part of the way
  (its Python module alone), opens as the whole app since 1.439, slowly
  (see its row).
- **Swift apps and the download.** Swift's runtime was missing from the
  downloadable freemac image, and from Ferry's package, from 1.261 until
  1.316. In that time the apps below with Swift in them worked only in
  tests. 1.316 is the first download with Swift's runtime in it (see
  "Swift in the download" under the table).
- **Twelve apps have been built from their source** with Ferry's SDK,
  most by recipes in `ferry/apps/` (Flycut, Spectacle, ShiftIt, KeyCastr,
  MacPass, MacDown, Itsycal, TomatoBar, Sequel Pro, VLC, OBS and Gas
  Mask). All but Gas Mask link and run; KeyCastr and Sequel Pro only part
  of the way. Gas Mask still doesn't build from source, but its official
  download runs (1.318, see its row under "Official downloads").
- **Installers**: Ferry's Installer opens `.pkg` and `.dmg` files; MacPorts,
  XQuartz and Sequel Pro were tried and install, and most of the apps below
  were installed from their disk images through it.
- **What "works" means here.** Each app was used for the tasks named in its
  row, no more. Menus, preferences and dialogs that a row doesn't mention
  weren't checked. Nothing here was tried on Apple Silicon-only (arm64)
  builds, which Ferry doesn't run, or on Mac App Store copies, which are
  DRM-protected.
- **Not yet run again.** Many earlier rows were tried before later
  releases added things they lacked (asset catalogues and libcompression in
  1.271, system symbols in 1.289, mask drawing in 1.290, quieter idle apps
  in 1.293, drawing only what changed in 1.297, system symbols in nibs in
  1.311, and Swift's runtime in the download in 1.316). Their "missing"
  notes say what was missing at the time; some may already be fixed.

## Official downloads

The download named in each row is the app's own release (from its site or
its GitHub releases page), Intel or universal, with nothing changed.
"Since" is the freemac release (and Ferry version) in which it first did
what the row says, or the pull request for apps that landed between
releases. For an app with Swift in it, a release from 1.261 to 1.315 means
it did so in tests; from the download it runs only from 1.316 (see "Swift
in the download" below).

| App (version) | Built with | Since | Status | What works | Missing, wrong or not tried |
| --- | --- | --- | --- | --- | --- |
| Rectangle 0.87 | Swift, storyboard | 1.260 (Ferry 0.83); first run and settings 1.320 (0.138) | Works | First run: "Authorize Rectangle", then its welcome window, where Recommended saves and registers its Ctrl+Option shortcuts. With its default Cmd+Option shortcuts, Cmd+Option+Left and Right snap the front window to the left and right halves. Its settings window opens on its three tabs (Keyboard Shortcuts, Snap Areas, Settings), each fitted to its contents | Snapping was checked with the stand-in compositor in the tests, not yet on a real PC. Right after Recommended, with Rectangle's own settings window in front, its Ctrl+Option keys reached it but moved no window; that wasn't looked into further. Before 1.320 Recommended crashed it, its settings never opened past the first tab, and snapping wasn't seen working. Its pictures (Assets.car) and its updater's libcompression came in 1.271 |
| IINA 1.3.5 | Swift, mpv, FFmpeg | 1.262 (0.85) | Works | Opens a video and plays it, picture and sound, in its player window | Some buttons were blank (asset catalogue, read since 1.271); gesture recognizers follow mouse presses since 1.411 (not yet tried again in IINA); picture in picture has no play or pause buttons |
| Audacity 3.7.5 | wxWidgets, PortAudio | 1.263 (0.86) | Works | Opens a WAV and draws its waveform, plays it with the clock and playhead moving, records | A selected row in its lists isn't highlighted; its crash reporter has nowhere to send |
| OBS Studio 33.0.3 (Intel) | Qt 6, OpenGL | 1.263 (0.86) | Works | Opens past its first-run windows; records the screen (X11 and Wayland's portal) with sound, the microphone, and the test camera; H.264 with Core Audio's AAC | Its default "Desktop Audio" source is untried on a real sound server; a new Text source asks for Helvetica and draws nothing until a font is picked; about a quarter of frames are late under software OpenGL; no real webcam tried. See `docs/ferry-notes/obs.md` |
| Blender 4.5.18 LTS (and its `bpy` module from PyPI) | C++, Python, Metal, OpenAL, Core Audio clock | 1.439 (0.255); the module: PRs #332, #334 (after 1.263) | Works, slowly | Blender's official Intel Mac **app** opens with its window and editors on Ferry's software Metal: the default scene drawn shaded in the 3D viewport, an object picked and moved, edit mode, the menus, the animation played, a still rendered with EEVEE into Blender's render window (F12, 5½ minutes), the file saved with Save As in Blender's file window and read back. The **module**, on a Mac build of Python, builds a scene and renders it with Cycles, Workbench and EEVEE (shadows included) | Slow: with no graphics card behind Metal the viewport draws a few frames a second, and the first start compiles Blender's shaders for a minute and a half (kept for later starts). Blender shows its "Limited Platform Support" alert at each start, as it does for any graphics card it doesn't know; Continue Anyway goes on. Not tried in the app: sound, Cycles, sculpting, the video editor, add-ons, import and export |
| Godot 4.5.1 | C++, Vulkan on MoltenVK | PRs #335–#340 (after 1.263) | Works | Runs GDScript projects and draws 3D (lit floor, shadows, sky, text); the Project Manager and the editor open, with the running game in the editor's Game tab | No input devices behind its HID calls (game controllers) |
| HandBrake 1.9.2 | Objective-C, XPC helper | 1.264 (0.87), again 1.410 (0.226) | Works | Opens a video, shows its tracks, summary and preview, encodes it to H.264 with AAC sound that plays back; since 1.410 its Live Preview plays a clip of the encode (pause, play, rewind, the end, the Tracks menu) | Live Preview plays what the PC's GStreamer plugins can: WebM on a plain install, H.264 with GStreamer's libav plugins. Its updater (libcompression, available since 1.271, not re-run) and the queue's Delete button pictures |
| Obsidian 1.8.10 | Electron | 1.266 (0.89) | Works | Start page, Quick start makes a vault, the Welcome note and the graph view, typing edits and saves a note | Drawn in software: Ferry's OpenGL can't yet fill the surfaces Chromium composites into on the graphics card |
| FreeCAD 1.0.2 | Qt 5, Python, OpenCASCADE, Coin3D | 1.267 (0.90) | Works | Start page, opens the Part Design example, draws it in 3D and turns it with the navigation cube | Only that example was tried |
| darktable 5.2.1 | GTK 3 (Quartz backend) | PR #344 (after 1.267) | Works | Lighttable, opens a photo in the darkroom, applies modules (monochrome, vignetting), exports a JPEG | |
| KeePassXC 2.7.10 | Qt | PR #346 (after 1.267) | Works | Makes a KDBX 4 database with a password, adds and saves an entry, locks and unlocks it and shows the stored password | No Touch ID (LocalAuthentication always says no); YubiKeys go through this system's pcsc-lite and weren't tried with a real key |
| KeePassXC 2.8.0 | Qt 6.11, Botan | 1.340 (0.158) | Works | Its new-database wizard (encryption settings, password and its strength warning, save panel); an entry with a generated password from its password generator; saving, locking and unlocking the database; copying a user name, which it clears from the clipboard after 10 seconds | Its update check was answered No; nothing changed in Ferry for it |
| Zed 0.170.4 | Rust (GPUI), Metal | 1.268 (0.91) | Works | Opens its editor, draws with its own Metal shaders (rebuilt for the PC by `ferry-airc`) and takes typing, about a tenth of a second a key | Drawn by Ferry's software Metal, so slower than on a Mac's GPU |
| MacVim release 184 (Vim 9.2) | AppKit in Objective-C; each window's Vim a separate process over Distributed Objects; Core Text drawing; Sparkle updater | PR #348 (after 1.268); 1.397 (0.213) | Works | Its disk image opened; a Python file typed with syntax colours and saved, a file named at launch, tabs and a vertical split, mouse clicks, accented text, the settings window and its four panes, a file opened from the Open panel, a font chosen in the font panel, Quit with its own check | Run with no network, update checks off. Not tried: the Input and Advanced settings in use, full screen, printing, Touch Bar |
| kitty 0.37 | C, Python, OpenGL | 1.269 (0.92) | Works | Installs from its LZMA disk image, runs a shell in its window with typing and 256 colours | |
| Hex Fiend 2.18.1 | Objective-C, Swift | 1.270 (0.93); again 1.405 | Works | Opens a file, shows offsets, hex and text, selects, reads the selection in its data inspector, edits and saves; rests at 0% when idle since 1.293 (14% before); its settings window laid out as on a Mac (1.405) | Binary templates need Tcl, which Ferry doesn't provide |
| Anki 25.02.7 | Python, Qt WebEngine | PR #351 (after 1.270) | Works | Opens, shows its decks, adds a card and studies it, and keeps the progress | Its web views redraw a few seconds late |
| Shotcut 26.4.30 | Qt, MLT, FFmpeg | PR #352 (after 1.270) | Works | Draws its window, opens and plays a video with thumbnails and a waveform, takes a clip on the timeline, exports an H.264/AAC MP4 that plays | |
| Shotcut 26.11.15 | Qt 6, Qt Quick, MLT, FFmpeg | 1.340 (0.158) | Works | Opens a video and plays it with its audio meters, puts it on the timeline with thumbnails and a waveform, adds the Text: Simple filter, exports an MP4 through its melt process with the text burned in, saves the project and reopens it | Nothing changed in Ferry for it |
| Stats 3.1.1 | Swift | 1.271 (0.94), again 1.409 (0.225) | Works | Live CPU, memory, disk and network readings in the menu bar; a click opens an item's panel; its first-run setup window, page by page | Some network details show Unknown; Bluetooth, Wi-Fi details and location need frameworks Ferry lacks; its widgets need WidgetKit. It used more than a core while idle, retrying a ping socket Linux refused; freemac allows those since 1.293, not yet confirmed on a PC |
| SwiftBar 2.1.1 | Swift, SwiftUI (the Preferences package), Combine; Sparkle updater | 1.398 (0.214) | Works | Its zip opened; a shell script in its plugin folder shows its output in the menu bar and updates every 5 seconds; its menu with a submenu and a click that runs a command; "Updated 5 seconds ago"; its settings window with all five panes (General, Code Plugins with a plugin's details, Shortcut Plugins' table, Advanced, About) | Run with no network, its update check answered Don't Check. Menu text colours aren't shown (Linux menus have none). Not tried: shortcut plugins, streamable and ephemeral plugins, the plugin repository (online) |
| Neovide (official x86_64 build; version not recorded) with Neovim's Mac build | Rust (winit, Skia on Metal) | PR #354 (after 1.271) | Works | Opens and draws Neovim in its embedded font, types and saves files, near 0% CPU when idle | |
| Alacritty 0.14.0 | Rust (winit, glutin), OpenGL | 1.272 (0.95) | Works | Opens, starts a shell, takes typing, draws the output | No title-bar tabs; its input method preedit wasn't tried |
| Firefox 161 | Gecko, WebRender on OpenGL | 1.273 (0.96) | Works, limited test | Draws its tabs, toolbar and pages, takes clicks and typing, runs page scripts and canvas drawing, goes where you type in the address bar | **Only local pages and Firefox's own pages were tried** (the test machine has no internet). Video, sound and printing untried. Its content processes run without the Mac sandbox, which Ferry doesn't have, and Firefox says so under its toolbar; its crash reporter is off |
| DBeaver CE 26.2.5 | Java, Eclipse SWT | 1.274 (0.97) | Works | Connects to a SQLite database, browses it, SQL editor with highlighting and autocomplete, runs queries (toolbar Run and Command-\), results in its grid; Command-A and Command-S | Command-Return (run statement) doesn't fire reliably |
| Hammerspoon 1.0.0 | Objective-C, Lua | 1.274 (0.97) | Works | Runs its Lua config: alerts, timers, clipboard, menu bar item, `hs.canvas`, console; hotkeys tile other apps' windows; window filters; lists, raises and hides apps; updates itself to 1.1.1 with Sparkle (1.289) | Can't read other apps' buttons, menus or text (only what the desktop reports about their windows); accessibility notifications arrive up to a quarter of a second late; Sparkle's release notes were blank (no internet on the test machine) |
| Thonny 4.1.7 | Python, Tk | PR #360 (after 1.274) | Works | Welcome dialog, editor with syntax colours and auto-indent, its Python shell, Run prints a program's output | |
| Transmission 4.0.6 | Objective-C | 1.275 (0.98) | Works | Opens a .torrent, lists it with progress, pauses and resumes, verifies local data and seeds it | No tracker or peers reached (no internet). Since 1.402 the Add Torrent window's labels stay on one line and its Share button offers Copy (and Email where a mail app can be opened) |
| SuperCollider 3.14.1 (universal) | Qt, C++ | 1.276 (0.99) | Works | Its IDE, help browser and interpreter run; `s.boot` starts scsynth, which plays a tone through Core Audio | |
| Pinta 3.1.2 | C# on .NET 8, GTK 4 | 1.276 (0.99) | Works | Brushes, palette colours, rectangles and ellipses, the text tool, layers and history | Its menus and dialogs weren't tried; a popover near the bottom of the screen opens past its edge |
| Lapce 0.4.2 | Rust, wgpu | 1.277 (0.100) | Works | Opens with its editor and built-in terminal, opens, edits and saves a file | Its plugin list didn't load because the test machine's proxy blocks the plugin site |
| Logisim-evolution 5.1.0 | Java Swing | 1.277 (0.100) | Works | Places gates, pins and wires; the circuit simulates; typing in property fields and dialogs | |
| Double Commander 1.1.30 | Free Pascal, Lazarus | 1.277 (0.100) | Works | Both panes list folders, a double click opens one, F5 copies, F3 views a file | Tooltips are clipped; the viewer opens at the bottom right. `NetFS`, `NSBrowser` and the sharing service picker, which it looked for, were added in 1.400 but it hasn't been tried again since |
| UVtools 7.1.2 | Avalonia on .NET 10 | 1.277 (0.100) | Works | Opens its demo print file, runs its tools (Flip checked layer by layer), saves; menus, tool windows, questions and the save panel show | The 3D preview needs OpenGL and wasn't tried |
| TextMate 2.0.23 | Objective-C++ | 1.277 (0.100); again 1.290, 1.403, 1.404 | Works | Opens a file with syntax colours and line numbers, typing, Ctrl+S saves, unpacks its bundles on first launch, fold arrows (1.290); the Find window with Find, Replace All and Find All (matches in bold), Escape to close it, and every Preferences pane (1.403); its Projects pattern fields at full width, its Terminal notes wrapped (1.404) | Its bundle list is empty with no internet (the list is downloaded) |
| Quicksilver 2.4.3 | Objective-C | 1.277 (0.100) | Works | Its setup assistant, the Accessibility question through freemac's own dialog, Control-Space opens its search, typing finds catalogue items and their actions | |
| LocalSend 1.17.0 | Dart, Flutter (Metal) | 1.277 (0.100) | Works | Opens, finds the network and announces itself; its Receive, Send and Settings pages; typing in its text box | Sending to another device untried (none on the test network); no title-bar buttons (it asks for a hidden title bar) |
| Skim (version not recorded) | Objective-C, PDFKit | 1.278 (0.101) | Works | Opens a PDF and its chapter list, turns pages, a text note takes typing and is saved with the file and shown again | |
| NetNewsWire 6.1.10 | Swift, storyboards | 1.278 (0.101), again 1.407 (0.223) | Works | Its sidebar of feeds, the New Feed sheet adds a feed, its articles listed and shown in the web article view; toolbar pictures since 1.289; the feed icon in each article's header since 1.407 (a broken picture before), and the address at the top of the New Feed box as it is typed | Feeds on the open web untried (the feed was served from the test machine); Spotlight, Share and AppleScript parts run without those frameworks |
| BibDesk 1.9.14 | Objective-C | 1.279 (0.102) | Works | Opens a .bib file and lists its references, shows the formatted preview, edits a field, saves and reopens with the change | |
| TomatoBar 3.6.1 | Swift, SwiftUI | 1.279 (0.102) | Works | Its menu bar panel, the interval arrows, tabs, switches, and Start running the countdown in the menu bar | The Settings tab's longer labels are cut short; its global shortcut can't be recorded |
| CodeEdit 0.3.6 | Swift, SwiftUI, AppKit; SwiftTerm, CodeEditSourceEditor | 1.280 (0.103), 1.399 (0.215); again 1.406 (0.222), 1.412 (0.228), 1.413 (0.229) | Works | Welcome window, a new file through the save panel, typing with syntax colours, indentation, minimap and line numbers; since 1.399 a project folder opened at launch: its file tree, files opened in turn in a tab with its jump bar, Python edited and saved with its colours, the line and column shown as the cursor moves, and the built-in terminal running the file | Run with no network. Since 1.406 its menus' command groups are in their places; since 1.412 all of them (most sat in a group and were dropped), the app menu is named CodeEdit, and Settings… (Cmd-comma) opens its settings window, whose sidebar picks each page (it crashed before); since 1.413 a page longer than the window scrolls with the wheel, to the end of its list of themes; extensions (they need ExtensionKit), source control and Clone Git Repository (online) untried. The terminal's row in its list shows as an edit field. Extra spaces after auto-indentation then a closing brace can crash it (CodeEdit's own text view) |
| Maccy 2.8.0 | Swift, SwiftUI, SwiftData | 1.282 (0.105) | Works | Keeps a clipboard history between runs, search filters it, Return copies the chosen item back; Preferences with all five panes (1.283); opened from 1.316's Ferry package | Sparkle says it can't check for updates, on purpose (see below) |
| Keka 1.6.8 | Objective-C, Swift | 1.285 (0.108) | Works | Extracts zip, 7z and tar.gz beside the archive, compresses a folder to zip; main window and Preferences | Its Finder extension (Compress and Extract in the file manager's menu) isn't loaded |
| Ice 0.11.12 | Swift, SwiftUI | 1.286 (0.109); hiding items 1.317 (0.135) | Works | Its menu bar icon and menu; its Settings window with every pane, switches and pop-ups that change and keep its settings; hides other apps' menu bar items behind its divider and a click on its icon shows them again (since 1.317, Linux apps' items too); rests at about 1% of a core when idle since 1.293 (a whole core before) | Its Menu Bar Layout pane asks for screen recording permission, as a Mac does before it is given |
| CotEditor 7.2.0 | Swift 6.2, SwiftUI, for macOS 26 | 1.288 (0.111) | Works | Its document window with toolbar, editor and status bar; typing keeps each line's indentation; the status bar counts follow; Command-S saves through the save panel | The navigation bar above the text is empty |
| PDFsam Basic 5.3.2 | Java, JavaFX (OpenGL) | 1.288 (0.111) | Works, limited test (tested fully as 5.4.1 in 1.362, below) | Opens on its home page of tools; the Split tool's page opens | Splitting or merging a PDF wasn't reported; needs an OpenGL driver (blank window without one) |
| JabRef 5.15 | Java, JavaFX with a web view (OpenGL) | 1.288 (0.111), 1.363 (0.179) | Works | New library, adds an article, the preview drawn by its web view, Command-S saves the `.bib`; in 1.363 also citation keys, search, Save As (one format list in the Save panel), the Open panel's `.bib` filter, the last library reopened on the next start, the BibTeX source tab, a group made and entries dragged onto it, Command-Q | Needs an OpenGL driver (blank window without one); its online lookups (web search, related articles) weren't tried, since they reach the internet |
| Kanri 0.8.2 | Tauri (Rust, WebKitGTK) | 1.288 (0.111) | Works | Makes a board, adds a card, keeps the board after quitting | Needs WebKitGTK and OpenGL (blank window without them) |
| Kap 3.6.0 | Electron 13, Swift recorder (aperture) | 1.291 (0.114) | Works | Asks for screen recording permission, shows its cropper bar, records the whole screen to an H.264 MP4, stops from its menu bar icon, plays the recording in its editor | Exporting wasn't reported; its own HTTPS checks (updates, plugins) failed until 1.292 |
| Syncthing for macOS 1.30.0-1 | Objective-C and Swift, Go service | 1.292 (0.115) | Works | Starts the Syncthing service, shows its status and folders in its menu; Preferences' Test reaches the service; two services under Ferry synced a 3 MB file over 127.0.0.1 | Only tried between two services on one machine; Go's SRV and TXT lookups go unanswered; the Preferences toolbar is empty, as on a Mac |
| qBittorrent 5.2.3 | Qt 6, libtorrent | 1.295 (0.117) | Works | Main window, Preferences, the Add torrent links sheet, the file picker and the add-torrent dialog; a test torrent of a local file added, checked and seeding, on the freemac desktop too | No tracker or peers tried (a private test torrent, no internet) |
| KiCad 10.0.8 (universal) | C++, wxWidgets, OpenGL | 1.296 (0.118) | Works | Project window, schematic editor, PCB editor and 3D viewer open the pic_programmer demo; items picked, zoom, the board turned in 3D; no processor use when idle | Only the demo project was tried; the 3D viewer's Presets list shows no choice at first; tree triangles are drawn as circles |
| AltTab 11.7.1 | Swift | 1.299 (0.120) | Works | Option+Tab shows its switcher with a tile per window, Tab moves along, letting go of Option raises that window | Tiles show the app's icon, not a live picture of the window; its own menus show in the menu bar while the switcher is up |
| AeroSpace 0.21.3-Beta | Swift, SwiftUI | 1.301 (0.121) | Works | Tiles windows side by side, numbered workspaces, Option-key shortcuts, the `aerospace` command (list, close, move to a workspace); the workspace number in the menu bar | A window that can't be made narrow enough overlaps its neighbour; each `aerospace` command takes about a second |
| Pearcleaner 5.4.3 | Swift, SwiftUI | 1.304 (0.122) | Works, limited test | Lists the apps in Applications with their icons and sizes, shows the disk's space, in its own SwiftUI styles | Choosing an app to see its leftover files wasn't tried; its privileged helper (for files outside the home folder) isn't available; its update check fails where GitHub's API refuses it |
| Loop 1.4.0 | Swift, SwiftUI | 1.305 (0.123) | Works, limited test | Its settings window: sidebar, icon grid with "25 Loops left", toggles and sliders, the Radial Menu page's live ring preview | Its radial menu on its trigger key and moving other apps' windows weren't tried; SF Symbols show as boxes |
| WezTerm 20240203-110809-5046fc22 | Rust, its own Cocoa code | 1.305 (0.123) | Works | Opens, runs a shell, takes typing | |
| MonitorControl 4.3.3 | Swift, nibs | 1.306 (0.124) | Works, limited test | Its welcome window; Settings from its menu bar item with all five panes; the Displays pane lists this PC's display | Brightness and volume on a real external display (DDC) not tried; the display's name reads Unknown; the About pane cuts the app's name short |
| Sequel Ace 6.1.0 | Objective-C, Swift | 1.307 (0.125) | Works | Connects to a MariaDB server, lists its tables, Content, Structure and Table Info, runs queries typed in its editor and shows the results | Editing rows in place, export, import and SSH connections untried |
| LMMS 1.2.2 | Qt 5, SDL, PortAudio | 1.308 (0.126) | Works | Its Song Editor plays a demo song with sound; the piano roll edits a pattern; ZynAddSubFX opens its own window | Carla's plug-in libraries don't load (they need a separate Carla.app); playing takes about a third of a core |
| UTM 5.0.9 | Swift, SwiftUI, QEMU | 1.309 (0.127); VM 1.310 (0.128); network 1.311 (0.129); shared and bridged 1.319 (0.137) | Works | The new-machine wizard makes a Linux machine; it boots freemac's live CD to its shell in the VM window, takes typing, and is online through QEMU's emulated network, Shared Network (an address from freemac) or Bridged Network (an address from the wired network's router) | Bridged Network needs a wired connection (Wi-Fi can't be bridged; Shared works over it); the VM window opened behind the main window (1.310) |
| calibre 9.19.0 | Python, Qt 6, Qt WebEngine | 1.311 (0.129) | Works | Installs from its LZMA disk image; the welcome wizard and the library window; its e-book viewer opens a book and turns its pages | The e-book editor and conversion untried |
| Gas Mask 0.8.6 | Objective-C, nibs | 1.318 (0.136) | Works, limited test | Its window with the hosts list and the editor, colours for addresses and comments, its toolbar pictures, the Create menu (Local, Remote, Combined); makes a local hosts file, renames it, edits it and saves it with Command-S | Activating a hosts file (making it the system's) asks for administrator rights, which Ferry doesn't give a Mac app, so it can't change the computer's hosts file; its remote and combined files and its menu bar item weren't tried |
| Mos 3.5.0 | Swift, nibs and a storyboard | 1.321 (0.139) | Works | Its first-run window and Accessibility check; with it running, a mouse wheel scrolls smoothly in every app, Mac apps and freemac's own, through the desktop | Its menu bar item and settings weren't tried on a desktop; its per-app exceptions weren't tried; a notch scrolls a little further in GTK apps than in Qt ones |
| VSCodium 1.143.17232 | Electron 43 | 1.322 (0.140) | Works | Opens a folder and files, edits and saves them, the command palette and Quick Open, the integrated terminal runs bash and programs in it, the JSON language server marks mistakes in the Problems panel | Extensions from the marketplace and debugging weren't tried; drawn in software, as Obsidian is; Restricted Mode asks whether to trust a folder, as on a Mac |
| Ollama 0.40.21 | Go 1.26, llama.cpp, WebKit | 1.323 (0.141) | Works | Its app opens its welcome window and, used locally, starts its server; `ollama create` makes a model from a GGUF file, `ollama list` lists it and `ollama run` answers a prompt; its copy button copies to the clipboard | Tried only with a tiny model made on the test machine, which can't reach Ollama's model library, so its answers were nonsense by design; runs on the processor, not a graphics card; its menu bar item wasn't tried |
| LosslessCut 3.70.2 | Electron, bundled ffmpeg 8.1 | 1.324 (0.142) | Works | Opens a video given to it on the command line, shows and plays it, marks a segment with I and O, and exports it with its own ffmpeg and ffprobe | Opening a file from its File menu, dragging one onto it and its other export modes weren't tried; drawn in software, as Obsidian is |
| Espanso 2.4.1 | Rust, wxWidgets, global key monitor | 1.325 (0.143) | Works | Its first-run wizard and Accessibility check; expands `:espanso` and `:date` as you type in another app, and Backspace undoes an expansion; registers itself to start at login with launchctl; since 1.326 its "Add to PATH" step asks for an administrator's password and links the `espanso` command into /usr/local/bin, through Ferry's own AppleScript | Its search bar and forms weren't tried |
| OrcaSlicer 2.5.3 | C++, wxWidgets, OpenGL, WebKit | 1.327 (0.145) | Works | Its setup wizard (printer, filaments, Stealth Mode); the Prepare page and its 3D plate; importing an STL file, slicing it, the Preview with its layers, times and filament, and exporting the G-code | Its Device page with a printer, Orca Cloud, the Bambu network plug-in and STEP files weren't tried; its text tool finds no Mac system fonts; the 3D view is drawn in software on a PC with no graphics card |
| UltiMaker Cura 5.11.0 | Python 3, PyQt 6, Qt Quick, OpenGL, CuraEngine (C++) | 1.328 (0.146) | Works | Its setup wizard (agreement, printer search, machine settings, release notes); the 3D build plate; opening an STL file, slicing it with its CuraEngine, the layer preview with its time and filament, and saving the G-code | Signing in, the Marketplace and network printers weren't tried; its anonymous slice reports can't reach UltiMaker from the test machine; the 3D view is drawn in software on a PC with no graphics card |
| Stellarium 26.3 | C++, Qt 6, OpenGL 3.3, QJSEngine | 1.328 (0.146) | Works | The sky with stars, atmosphere and ground; search (Saturn with its rings and moons); the location window and its map; settings; its scripts (Jupiter's moons); screenshots | Its online catalogues can't be reached from the test machine; its GPS button needs a Qt permission plug-in the app doesn't bring, so it can't find the computer's location, as on a Mac; about 10 to 24 frames a second in software |
| Xournal++ 1.3.5 | C++, GTK 3 (Quartz), cairo, poppler | 1.329 (0.147) | Works | Its notebook page; the pen, highlighter and text tool; saving a .xopp file through its save dialog; opening a PDF, marking it up and exporting it as a new PDF | Audio recording, Lua plug-ins, LaTeX and a tablet's pressure weren't tried; 1.3.8's download names its PDF library through a search path it never sets, so it doesn't start |
| Gaphor 3.3.2 | Python 3, PyGObject, GTK 4 (macOS backend), PyObjC | 1.330 (0.148) | Works | Its welcome window and the UML example; opening a diagram and adding a class to it; saving the model through the Save panel; after a restart, the model under Recently Opened and opened again through Open Model… | SysML, C4 and other model kinds, code generation and export to pictures weren't tried; two small help icons in its property editor show as boxes |
| MeshLab 2025.07 | C++, Qt 5.15, OpenGL | 1.331 (0.149) | Works | Its usage-statistics question and its Open Options dialog; opening an STL mesh, turning it in 3D, smoothing it with a filter; saving it in place, and as PLY and OBJ through Export Mesh As and its Format menu; importing the saved PLY back as a second layer | Its other filters, painting, measuring, aligning scans and rendering snapshots weren't tried; once a mesh is open its main window grows and can run past the bottom of a small screen |
| Scribus 1.6.6 | C++, Qt 5.15.12, cairo, poppler | 1.332 (0.150) | Works | A new document; a text frame with typed text and a polygon; saving the .sla and opening it again; an image frame, its Get Image dialog with a preview, and fitting the image to the frame from the frame's right-click menu; exporting the page with its image as a PDF, and the question before replacing the PDF | Master pages, colour management, scripting and printing weren't tried |
| Hydrogen 1.2.4 | C++, Qt 5, Core Audio (output unit), libsndfile, liblo | 1.335 (0.153) | Works | Its song and pattern editors, the GMRockKit drum kit; a kick, snare and hi-hat pattern programmed with the mouse and heard at 120 beats a minute; the song saved and opened again; the song exported to a FLAC file (the beat heard in it) and played again afterwards; the mixer and instrument rack | Not tried: MIDI input from a real keyboard, JACK, the sample editor (it needs Rubber Band), LADSPA effects. Its Core Audio driver asks the output device for its input latency, which a device with no input doesn't have, so it logs an error at start, as on a Mac |
| GnuCash 5.10 | C and C++, GTK 3 (Quartz), WebKitGTK, Guile Scheme, libdbi and SQLite | 1.337 (0.155) | Works | Its new-book assistant; accounts and a few transactions entered in a register; the book saved as SQLite and as XML (Save As and its Data Format list) and opened again, with edits after reopening; the account tree opened and closed; the Balance Sheet and the Expense pie chart, drawn in its web view | Not tried: online banking (AqBanking), importing bank files, scheduled transactions, business features, printing. It warns about a lock from an earlier run that didn't close, as on a Mac |
| Mumble 1.5.735 | C++, Qt 5 (built in), Core Audio (AUHAL), Opus, Speex, protobuf, Bonjour | 1.338 (0.156) | Works | Its Audio Tuning Wizard: input and output devices picked from its lists, the latency and volume pages, the Voice Activity Detection page with a live level from the microphone, Finish; its certificate wizard making a new certificate; the server list, its question about public servers (answered No), Add Server saving a favourite that shows on the next start; Settings | Not tried: connecting to a server (none could be reached from the test machine), push-to-talk keys, the overlay, positional audio. Servers near by aren't listed, since Bonjour's service isn't there (Mumble says so in its log and carries on) |
| Avidemux 2.8.1 (Qt 6) | C++, Qt 6, FFmpeg (libavcodec, libavformat), x264, OpenGL, Core Audio | 1.339 (0.157) | Works | A video opened from the command line shows its first frame and plays; the Properties and Decoder Options dialogs; the Video Output, Audio Output and Output Format lists (Mpeg4 AVC (x264) and MP4 Muxer chosen); the muxer's Configure dialog; saving through the save dialog, which encodes with x264 to an MP4 that plays elsewhere; the Video Filter Manager with Add Borders set up, its preview, and a save that has the border | Not tried: cutting with the A and B markers, other encoders, audio encoding, subtitles, scripting and batch jobs. Sound wasn't heard, since the test machine has no sound server it can reach |
| LibreCAD 2.2.1.6 | C++, Qt 6, muParser, libdxfrw | 1.340 (0.158) | Works | Its first-start dialog for units and language; the main window maximized, as it asks; lines and a circle drawn from its command line; Zoom Auto; the drawing saved as DXF 2007 through the save panel and opened again through the open panel; print preview, and Export as PDF writing a PDF of the drawing | Not tried: dimensions, hatching, blocks, layers beyond the default, plug-ins, printing to a printer. Its window came up small on the first start until zoom worked before a window is shown (fixed in 1.340) |
| Tiled 1.12.2 | C++, Qt 6.11 widgets, QtConcurrent, QML scripting | 1.340 (0.158) | Works | Its welcome page; New Map; New Tileset from a picture, chosen in the open panel; painting with the bucket fill and the stamp brush, a dragged row included; saving a .tmx through the save panel and reopening it from the command line (handed to the running copy, which opens it); the File menu; Export As Image, which writes the map as a PNG | Its update check and news feed were turned off first, to keep the test machine from reaching the internet; its window used to come up a third off the screen (fixed in 1.340) |
| DOSBox Staging 0.83.1 | C++, SDL 2, OpenGL (its CRT shader), Core Audio through SDL, FluidSynth, Munt | 1.341 (0.159) | Works | Its welcome screen and DOS prompt; `ver` and `mem`; a folder of the Mac's mounted as drive C, listed and a text file typed; a program drawing in VGA mode 13h; a program sounding the PC speaker, recorded at its 440 Hz; Alt+Return to full screen and back; its settings file made in `~/Library/Preferences` | Not tried: real games, a CD image, MIDI music, joysticks, networking. Without a graphics card its CRT shader runs in software, which takes about two cores |
| Gramps 6.0.8 | Python 3, GTK 3 (its Mac backend) through PyGObject, SQLite, Graphviz | 1.343 (0.161) | Works | The Family Trees manager, a new tree, and a stale lock broken; its example tree (2,157 people, 762 families, 3,432 events) imported through the open panel; the People, Pedigree and Fan Chart views; Edit Person; the Database Summary report saved as a PDF; the Hourglass Graph drawn by its bundled Graphviz into a PDF; quit and reopened with its settings kept | Its Graphviz charts run a Mac program from the shell, which needs Ferry's binfmt registration; freemac and the .deb set it up. Not tried: GEDCOM export, the Geography view's maps (they need the internet), addons. Its addon update check is off as it ships |
| Sioyek 2.0 | C++, Qt 5, MuPDF, OpenGL, SQLite | 1.349 (0.167) | Works | Started with a PDF and from its Open panel; paging, zoom, fitting to the window, dark mode; search, with the next and previous result; its command palette, filtered as it is typed; bookmarks; its table of contents, filtered and jumped from; text selected with the mouse and copied to the clipboard with Cmd-C; Cmd-Q, and the next start opens the file at the page it was left on | Its update check is off in its settings file, and it was run with no network. On a test display with no window manager its window comes up at 500 by 500, as Qt asks the desktop to maximize it. Not tried: highlights, portals, Synctex, its second window, printing, and its paper downloads, which need the web |
| PDFsam Basic 5.4.1 | Java 21 with JavaFX 23 (Prism over OpenGL, fonts through Core Text), Sejda and PDFBox | 1.362 (0.178) | Works | Its home page of tools; Merge with two PDFs added through the Open panel, run to a new file of five pages; Split after page 3 into a folder picked in the folder chooser; Rotate by 90 degrees, with its question about files of the same name; its settings, kept after Cmd-Q and a restart | Its update check and statistics were turned off; run with no network |
| Natron 2.5.0 | C++, Qt 4.8 (Carbon and Cocoa), OpenFX plug-ins (openfx-io with OpenImageIO, openfx-misc), OpenGL, Python 3 | 1.361 (0.177) | Works | Its main window with the viewer, node graph and properties; a picture read through its own file dialog and shown in the OpenGL viewer; a Blur node with its size typed in; a Write node, its Frame Range list, and a render to PNG; the project saved, reopened after a restart, and its autosave offered after an unclean exit; Cmd-Q | Ferry adds about 40 older Carbon, Core Foundation and libSystem calls; keeps a named locale's `ctype<char>` locale, which crashed loading its plug-ins; gives the closest pixel format to a 32-bit depth buffer and loads OpenGL's bundle; draws Qt 4's tracks, menus, text and window frames through HITheme; gives key and mouse events Carbon forms, for typing and its drop-down lists; and doesn't tell an app a menu opened while its own pop-up shows. It was run with no network; its text draws dim and its menus show a thin white line at the top and bottom |
| AppFlowy 0.15.1 | Dart and Flutter (FlutterMacOS, Skia), a Rust core through Dart FFI, SQLite, pdfrx (PDFium) | 1.360 (0.176) | Works | Opened in its local mode with no account; pages made from the sidebar; text with Markdown shortcuts (bold, bullets) and the slash menu; an inline grid with text, select and checkbox columns; the page menu; Export to Markdown through the Save panel, with the grid as CSV in the zip; Settings, where Dark switches the whole app; notes kept after a restart; Cmd-Q and the menu bar's Quit | Ferry gives a window its title bar buttons (`standardWindowButton:`), which AppFlowy moves itself and crashed without; copies code in place for Dart's callbacks (`vm_remap` at a fixed address); answers `which osascript`, shows a save panel for `choose file name` and reads `/Volumes/Macintosh HD` as the disk, for the Flutter file picker; and offers a Flutter app's unused Command keys to its menus. It was run with no network, so its update check found nothing; its cloud sync and AI need an account and weren't tried |
| DB Browser for SQLite 3.13.1 | C++, Qt 5, QScintilla, SQLCipher, universal build | 1.359 (0.175) | Works | A new database made through the Save panel, a table made with its dialog and filled in Browse Data; a cell edited in the Edit Database Cell dock; a filter on a column; Write Changes saved to the file; SQL run in its editor with highlighting and completion, and the results in a grid; a plot of the results; a table exported to CSV and another imported from CSV; the file reopened from Recent Files; Preferences; its native menus; Cmd-Q, which asks about unsaved SQL tabs | No change to Ferry was needed. Its update check and remote features were turned off in its settings and it was run with no network. Not tried: encrypted (SQLCipher) databases, its DBHub.io sync, extensions |
| Bruno 4.4.0 | JavaScript and React on Electron, with collections kept as plain files | 1.357 (0.175) | Works | A collection made in a new folder; a GET request to a local server, its JSON answer shown with its status, time and size; a test script on the answer, passed; the request saved, and the collection and request kept after Cmd-Q and a restart; its keyboard hints with ⌘ and ↩ | Its update downloads and usage statistics were turned off and it was run with no network. Not tried: its paid version, Git sync, OAuth, gRPC and WebSocket requests, the command-line runner |
| Notesnook 3.4.14 | TypeScript and React on Electron, with notes kept in SQLite | 1.357 (0.175) | Works | Offline mode with no account; notes typed and saved, a tag, search, a note pinned and linked to a new notebook from its context menu, Markdown export through the Save panel, dark mode, everything kept after Cmd-Q and a restart | Automatic updates were turned off and it was run with no network. Not tried: its account, sync and vault, reminders, attachments |
| Logseq 2.0.4 | ClojureScript on Electron, with a local graph of Markdown files | 1.357 (0.174) | Works | Journal notes, page links and linked references, search, the graph view, dark theme, a page exported as text and HTML, the graph exported as a Markdown zip through the Save panel, notes kept after a restart, Cmd-Q | No change to Ferry was needed. Auto-update and usage data were turned off and it was run with no network. Not tried: its sync, which needs an account; plugins; whiteboards; PDF annotation |
| Beekeeper Studio 6.3.5 | TypeScript and Vue on Electron 39, with SQLite through a native Node module | 1.356 (0.174) | Works | Its demo SQLite database: tables listed, a table's rows shown, a cell edited and saved to the file, a query run in its editor; a table exported to CSV in Downloads; View > Appearance with its themes and dark mode; a new SQLite database made with its Save panel, saved as a connection, a table created and filled with a query, and the connection and theme kept after a restart; its native menus; Cmd-Q, which asks about an unsaved query tab | Its update checks for the app, plugins and themes were turned off in its settings, and it was run with no network. Exporting several tables at once, import, the JSON sidebar, the AI shell and community themes are in its paid version, which wasn't tried. Not tried: server databases such as Postgres or MySQL, SSH tunnels, backups |
| Joplin 3.7.24 | TypeScript and React on Electron, SQLite, with its own plugins | 1.355 (0.173) | Works | Its first window with the Welcome notebook; a new note typed and saved as it is typed; a new notebook with a note in it; search; File > Export all > HTML, written to a folder chosen in its folder panel; its Options (General, Application), whose changes are kept; its native menus; Cmd-Q | Its update check was turned off in its Options, and it was run with no network: it looks for its plugin repository and its geolocation as it starts and does without them. Not tried: syncing, encryption, the rich-text editor's images and attachments, plugins from its repository, the Web Clipper |
| Zettlr 4.11.0 | TypeScript and Vue on Electron, with its own pandoc (Haskell) for exports | 1.354 (0.172) | Works | Its first window; a folder opened as a workspace with File > Open workspace…; a Markdown note edited and saved with Cmd-S; File > Export… to HTML, written by the pandoc it carries; its Settings (General, Appearance, Spellchecking), whose changes are kept; spelling checked as you type once a language is ticked; Cmd-Q | Its update check was turned off in its settings, and it was run with no network. Its export runs pandoc through the shell, which hands a Mac program to Ferry through binfmt_misc, as freemac sets up; without that, the system's own pandoc (if any) would run instead. "Open after export" was left unticked. Not tried: citations, PDF export (it needs a LaTeX setup), Zettelkasten links, its graph view |
| Pixelorama 1.2.4 | GDScript on the Godot engine 4 (C++), OpenGL 3 | 1.353 (0.171) | Works | Its splash window and New dialog; drawing with the pencil; a second layer and a second frame; Cmd-S to its own Save dialog and the .pxo project opened again from File > Recent projects; Cmd-E to its Export dialog, which writes a PNG for each frame; its native menus (File, Edit, Select, Project, Effects, View and the rest) and Preferences; Cmd-Q | It has no update check, and it was run with no network. Its colour picker asks for screen recording to pick colours from the screen, which wasn't allowed for it. Cmd-Q does nothing while its splash window is open, as Godot hands menu shortcuts to the app, whose open dialog takes them. Not tried: tilemaps, 3D layers, extensions, importing a sprite sheet, video export (it needs FFmpeg) |
| MuseScore Studio 4.7.8 | C++, Qt 6 (QML and Qt Quick), FluidSynth, OpenGL, crashpad | 1.352 (0.170) | Works | Its first-start steps; a new score for flute from the New Score dialog; notes typed in with the keyboard; playback with the cursor moving along the score and the mixer's meters moving, and its sound a rising flute scale; Cmd-S to its Save panel and the score opened again from the command line; File > Export to a PDF through its Save panel; the Mixer and other panels from the View menu; Settings, with its update check turned off; Cmd-Q | Its update check is off in its Settings, and it was run with no network: it looks for its Learn videos and MuseSounds as it starts, and its crash reporter is set to send crash reports by itself. Not tried: MuseSounds and Muse Hub, saving to the cloud, publishing, MIDI keyboards, printing, parts |
| Flameshot 15.0.0 | C++, Qt 6 (widgets, QML), QHotkey, KDSingleApplication | 1.351 (0.169) | Works | Its background process with its menu-bar icon; `flameshot gui`: the whole screen dimmed, an area dragged out, marked up with an arrow, a rectangle and text, then saved as PNG through its Save panel, which opens in Pictures, and copied with Ctrl-C, after which the picture pastes in other apps once it has quit; `flameshot config` with its General and Shortcuts tabs, and its shortcuts set up. Not tried: pinning a capture, uploading (it needs the network), the launcher, a delayed capture, and its global shortcut, which Ferry doesn't give Mac apps yet |
| Rnote 0.14.2 | Rust, GTK 4 (its Mac backend), libadwaita, librsvg | 1.350 (0.168) | Works | A new document drawn on with the pen in five colours and three widths; Undo and Redo with Ctrl-Z and Ctrl-Shift-Z; Ctrl-S to its Save panel, and the file opened again; its main menu, with the dark colour scheme, Settings and its switches, and Export Document to a PDF chosen in its Save panel; Ctrl-Q. Not tried: the text and selection tools, image import, PNG and SVG export, printing, and a pen with pressure |
| MacDown 0.7.2 | Objective-C, Cocoa, the older WebKit `WebView` (its live preview), hoedown, Prism | 1.348 (0.166) | Works | Started with a file; typing in the editor, its syntax colours, and the preview kept up as it is typed; saving; all five settings panes (General, Markdown, Editor, Rendering, Terminal); a file opened again from Open Recent; Export to HTML with its styles, and Export to PDF, which writes the page with its text; Cmd-Z undoes a run of typing; Cmd-Q with unsaved changes saves them, as MacDown autosaves | Its Sparkle update check is off, and it was run with no network, so the prompt asking to check for updates is never shown. Not tried: printing to a printer, MathJax, themes of its own, installing its `macdown` command from the Terminal pane |
| Processing 4.5.8 | Java 17 (jpackage), Kotlin, Compose Desktop drawn by Skia, Swing, JOGL 2.6 (OpenGL) | 1.347 (0.165) | Works | Started from its app; the welcome window with its example sketches; a new sketch typed in the editor with its colours; a 2D sketch that follows the mouse, a 3D one (a lit cube that turns), the MoveEye example whose camera follows the mouse, and an SVG example, each in a Java virtual machine of its own; Cmd-S to the save panel, and the sketch opened again from My Sketches; Cmd-R runs a sketch from its menu; Cmd-Q with unsaved changes asks to save, and Don't Save quits | It downloads its list of libraries at every start with no setting to stop it, so it was run here with no network; update checks are off in its preferences. Skia falls back from Metal to drawing on the processor. Not tried: the libraries, modes and tools managers (they need the network), exporting an app, the debugger, P2D sketches with shaders |
| Wings 3D 2.3 | Erlang/OTP (its own virtual machine), wxWidgets 3 (Cocoa), OpenGL, OpenCL | 1.346 (0.164) | Works | Started from its app; the splash and the light for the shaded view built with OpenCL on the processor; a cube made from the right-click menu, a face picked and extruded; Cmd-S to the save panel, and the model opened again with Cmd-O; the shaded view and the orthographic camera; Cmd-Q asks to save first | Its pop-up menus draw on a see-through window over the whole screen, which shows grey without the desktop's compositor. Building the light takes a few minutes the first time on a test machine with no graphics card. Not tried: subdivision, UV mapping, rendering, plug-ins, export to other formats |
| Brave 1.100.62 | Chromium 158 (C++, Objective-C), several processes over Mach ports, GPU drawing | 1.345 (0.163) | Works | Started with a local page, which drew with its JavaScript run; typing in a page and the address bar, a second tab and window, Settings (Cmd-,), Cmd-Q, and opening again; the page drew in 18 of 18 runs | Only local pages were tried. Its update checks, statistics, crash reports and sync are off as Ferry starts it, and its crash report prompt was answered Block. It shows a bar for `--no-sandbox`, as Ferry has no Mac app sandbox. The window buttons aren't drawn. Not tried: web sites, extensions, wallet, VPN, Tor, downloads, printing, video, sound |
| mGBA 0.10.5 | C, Qt 5.15 (linked into it), OpenGL, SDL 2 sound | 1.344 (0.162) | Works | Started with a game, and a game opened with File > Load ROM, whose panel lists only games and lists the files again when another format is picked; the game run at full speed with its picture drawn through OpenGL, its 440 Hz tone heard through SDL, and the arrow keys moving its box; the Settings window with its volume sliders drawn | The game tried was a small test written for this, as no real game can be in the repository. Not tried: real games, gamepads, the link cable, save states, shaders, recording. Its update check is off as Ferry starts it, and its Update settings show it never checked |
| FontForge 20230101 | C, its own toolkit on GTK 3 (its Mac backend), Cairo (its Quartz backend), Pango, Python 3 | 1.342 (0.160) | Works | Its splash and open dialog; a new font; a glyph opened from the font view and a rectangle drawn in it; the File menu; Generate Fonts, picking OpenType (CFF) from its format list, and the font it wrote read back by fontconfig; the font saved as a .sfd and reopened | Not tried: importing outlines, kerning and metrics windows, its Python scripting, printing |
| OpenShot 3.3.0 | Python 3, PyQt 5, Qt WebEngine (its timeline), libopenshot, FFmpeg, Core Audio | 1.336 (0.154) | Works | Its main window and timeline (a Qt WebEngine page); a video imported with its thumbnail; the clip put on the timeline with Add to Timeline and dragged from Project Files onto another track; the preview played with sound; the project saved as a .osp file and recovered after a restart; the project exported to MP4 (h.264 and AAC) | Not tried: effects, transitions, titles (they need Blender or Inkscape), hardware encoding. opening a project named on the command line (with an unsaved project waiting, OpenShot recovered that one instead) |
| Wireshark 4.4.20 | C, Qt 6, GLib, libpcap, Sparkle | 1.440 (0.256) | Works | Its main window with the list of network interfaces and their activity; a live capture on the loopback interface (run as root); display filters; the packet's layers and bytes; Follow TCP Stream; a capture saved with its Save dialog and opened again by name at launch; its update notice. Its command-line tools tshark and capinfos read the saved file | Capturing needs a user who may capture packets on this system: it was tried as root; an ordinary desktop user gets Wireshark's "You don't have permission to capture" note, and its ChmodBPF installer, made for Macs, doesn't change that. Not tried: wireless and USB capture, extcap tools, printing, the statistics windows, its menu bar's commands other than by their keys |
| Roblox 0.751 (the player) | C++, Luau, its own mimalloc, OpenGL, Crashpad | 1.441 (0.257) | Partly | Opens to its start screen; the Sign In and Create Account forms take the mouse and keyboard; its update check and its calls to its servers; its own log. Not tried: signing in and joining an experience (needs an account), so whether Roblox's anti-cheat lets the game run under Ferry isn't known; nothing is done to get round it. It draws with OpenGL (Mesa); 4 debug shaders don't compile. GameController, CoreML and Contacts aren't there. |
| Thunderbird 162.0 | C++ and Rust, Gecko (XUL) with its own widget code on AppKit, NSS, its own JavaScript engine | 1.448 (0.263) | Works | The account setup; with a POP3 and SMTP account on a local test server: the password prompt, new mail fetched, a message read, a reply written and sent; a contact added to the address book and kept over a restart; a calendar event made and shown; its menus in the desktop's menu bar; Cmd+Q | Until 1.448 it ended at the password prompt and on opening the calendar. Not tried: IMAP, encrypted connections to a real provider, OAuth sign-in, OpenPGP, attachments, chat, feeds, add-ons |
| VLC 3.0.21 | Objective-C, AppKit from nibs, libvlc with 300 plugins (FFmpeg, x264, CoreAudio output, an OpenGL video view), Sparkle | 1.447 (0.262) | Works | Its first-run questions; the main window; a film opened from the Open File panel and by name, with picture and sound; pause; seeking with the position slider by a click and by dragging; the volume slider; the playlist; Preferences; transcoding to MP4 from the command line (`-I dummy --sout`); its menus in the desktop's menu bar; Cmd+Q | Until 1.447 its position slider did nothing (see the Guide), and the Installer dated every file the moment of the copy, so VLC read all its plugins again at each start. Refuses to run as root, as on a Mac. Not tried: discs, network streams, capture, subtitles, effects, full screen |
| Kdenlive 26.12.0 | C++, Qt 6.8 (widgets, and Qt Quick on Metal and on OpenGL), KDE Frameworks 6, MLT, FFmpeg | 1.446 (0.261) | Works | The Quick Setup welcome; a clip added by name, with its thumbnail; the clip dragged to the timeline; frames in the project monitor and playback; Save to .kdenlive and that project opened by name; Render to File to an MP4 (H.264, AAC); `kdenlive --render` from the command line; Cmd+Q | Not tried: sound, effects and transitions, titles, proxy clips. The monitors are drawn in software, so large projects will be slow. Until 1.446 it ended before any window ("Failed to initialize graphics backend for Metal") |
| GIMP 3.0.8 | C, GTK 3 for the Mac, GEGL and babl, its own Python 3 and Script-Fu, plug-ins as separate programs | 1.446 (0.261) | Works | The welcome dialog; New Image; a paintbrush stroke with the mouse; undo and redo; Export As to PNG; Save to .xcf; a file opened by name; the unsaved-changes question on quit; `gimp-console` batch scripts in Script-Fu and in Python; its menus in the desktop's menu bar | Needed no change in Ferry. Not tried: a pressure tablet, filters with a preview, text layers, printing. Plug-ins print a harmless warning about the 'quartz' input method |
| Krita 5.3.5 (universal) | C++, Qt 5.15 (Krita's own build), KDE Frameworks 5, OpenGL canvas, its own Python 3 | 1.445 (0.260) | Works | Its start page; New Image; brush strokes on the canvas with the mouse; undo and redo; the toolbox and the colour, layers and brush preset panels; Save and Save As to .kra with the Save panel; the .kra opened by name; `krita --export` to PNG; its menus in the desktop's menu bar; Cmd+Q | Not tried: a pressure tablet, filters, animation, the Python scripter, G'MIC, the resource manager. A name typed with another extension gets .kra added unless the format is picked in the list |
| LibreOffice 26.2.7 | C++, VCL on Cocoa and Core Text, Skia, UNO, its own Python 3, Firebird's client library | 1.444 (0.259) | Works | The Start Center; Writer: the first-run dialog, typing, bold, the spelling underline, the word count, Cmd+S with the Mac save panel and LibreOffice's controls in it, the .odt read back; Calc: numbers and `=SUM`, saved as .ods; Impress's template picker, handed to the running instance; a .docx opened by name; `soffice --headless --convert-to` pdf, docx, txt and xlsx; Cmd+Q | Not tried: printing, Base, Draw, Math, macros and Python scripts, a slide show. The Start Center's window was "Unnamed Window" in the window list until 1.445. It notes Kerberos, CoreUI and a few accessibility names as missing and goes on without them |
| Inkscape 1.4 | C++, GTK 3 for the Mac (gtkmm), its own Python 3 for extensions, lib2geom, Cairo, the Mac's libxslt | 1.443 (0.258) | Works | Its welcome screen; a new document; rectangles, ellipses and text drawn; colours from the palette; undo and redo; Save and Save As with GTK's file chooser; a drawing opened by name at launch; export from the command line to PNG, PDF, XAML and FXG (an XSLT extension); an Adobe Illustrator SVG opened through its XSLT; its menus in the desktop's menu bar; Cmd+Q | Its first window opens small (GTK for the Mac doesn't maximize a window before it shows); a file name typed in Save As gets no .svg unless the file type is changed (Inkscape 1.4's own). Not tried: printing, the Export dialog, Python extensions from the window, tablets, the online image import |
| Cardinal 24.12 | C++, VCV Rack 2, DPF, pugl, OpenGL (NanoVG), RtAudio, libarchive | 1.334 (0.152) | Works | Its default patch running at about 30 frames a second; its menus, knobs and module browser; patch cables dragged between modules, a VCO heard at the right pitch; the right-click menu on a module; a patch saved (Save as) and opened again with its cables | Its standalone app only: its AU, VST2, VST3 and CLAP plug-ins need a host. Not tried: MIDI from a real keyboard, audio input, its remote and Carla modules |
| Surge XT 1.3.4 | C++, JUCE 7, Core Audio, Core MIDI | 1.333 (0.151) | Works | Its synth window with every panel drawn; the main menu and its submenus, which follow the pointer and spell every item in full; the on-screen keyboard (Workflow > Virtual Keyboard) playing a note at the right pitch until the key is let go | Its standalone app only: its AU and VST3 plug-ins need a host. Not tried: the patch browser's library, the tuning editor, MIDI from a real keyboard |
| Spyder 6.1.9 | Python 3.12 (conda-forge), PyQt 5.15 with Qt WebEngine, IPython and Jupyter's kernel over ZeroMQ, PyObjC 12, the Python language server | 1.372 (0.188) | Works | Its .pkg installed by Ferry's Installer, its 7 install scripts run; the editor; the IPython console, its kernel started in a separate process; a script run with F5, its printed result in the console and its matplotlib plot in the Plots pane; code completion | Installed as a normal user. Run with no network, its update check turned off and its donation appeal left closed. Not tried: the debugger, the profiler, the Variable Explorer's editors, projects, Git |
| MusicBrainz Picard 3.0.6 | Python 3.14 (PyInstaller), PyQt 6 with Qt Multimedia (FFmpeg), mutagen, PyObjC (AVFoundation, MediaPlayer), Chromaprint's fpcalc | 1.373 (0.189) | Works | Its disk image installed; its first-start note and setup; a folder of MP3 and FLAC files opened from its folder panel and from the command line, their tags read and clustered; a title edited and saved (the file checked with ffprobe); the files played in its player; an AcoustID fingerprint made by its own fpcalc; its Options window, nested menus and column menu | Run with no network and its update and plugin checks off, so nothing was looked up on MusicBrainz or AcoustID. Not tried: lookups, cover art, CD lookups, plugins, renaming and moving files |
| Avogadro 2 1.101.0 | Qt, OpenGL, Open Babel | 1.375 (0.191) | Works | Its disk image installed; atoms and bonds drawn with hydrogens added; caffeine inserted from SMILES and its geometry optimized; turned with the mouse; labels and display types; saved as .cjson and opened again; the atom table; the view exported as PNG | Run with no network; its online parts were not used. The Molecule Properties window opens very small. Not tried: crystals, surfaces and orbitals, animations, input generators, printing |
| Gephi 0.11.1 | Java 17 (its own), NetBeans platform, JOGL OpenGL in an NSOpenGLLayer, started by a shell script | 1.375 (0.191) | Works | Its disk image installed; the Les Misérables sample opened (77 nodes, 254 edges) and drawn in the graph view; ForceAtlas 2 run and stopped; Data Laboratory's node table; the Preview drawn with labels and exported to PDF; the US Airports sample (235 nodes, 1,297 edges) opened and zoomed | Run with no network; its update and plugin checks found nothing and Donate was never used. Its launcher runs a script that starts its Java, so Ferry must be registered for Mac programs (freemac does this). Not tried: statistics, filters, plugins, timeline, SVG and PNG export, printing |
| Meld 3.22.3 | Python 3.10 (its own), GTK 3 for the Mac with its own header bar | 1.376 (0.192) | Works | Its disk image installed; two files compared, a change copied across and saved; two folders compared, picked with the folder choosers; the window maximized and restored | Run with no network. Its menus are behind its own menu button, so the menu bar shows only the app menu. Not tried: three-way merges, version control views, printing |
| Veusz 4.2.1 | Python 3.13 and Qt 6 (PyQt6), packed with PyInstaller | 1.377 (0.193) | Works | Its disk image installed; a function and a dataset with error bars plotted; saved, opened again, exported as PDF and PNG; the print dialog and preferences opened | Run with no network, its update check and usage feedback turned off. EPS and PostScript export are greyed out, as in Qt 6 on a Mac. Not tried: importing data files, 3D plots, plugins |
| OpenRocket 24.12 | Java, with its own Java runtime and JOGL for 3D, started by install4j | 1.378 (0.194) | Works | Its disk image installed; an example design opened; flight simulations run and plotted; the rocket shown in 3D Finished and turned with the mouse | Run with no network, its release-note links, Help menu and update and bug reports not used. Not tried: designing a rocket from scratch, the optimizer, printing and exporting files |
| TeXstudio 4.9.10 | Qt 6, built for macOS 15 on Intel | 1.378 (0.194) | Works | Its zip unpacked and the app started; a document typed with syntax colours and its structure listed; saved as a .tex file through the save dialog and opened again; the toolbar and side panels drawn with its own icons; the maths symbol panel shown | Run with no network; its MacTeX link not followed. Not tried: compiling and the PDF viewer, as no LaTeX is installed here |
| Sloth 3.6 | Objective-C, running the Mac's lsof | 1.379 (0.195) | Works | Its zip unpacked and the app started; every process listed with its open files, folders and sockets; the list filtered by a search; Get Info shown for a file with its disk, permissions, type and the file command's description | Run with no network, its update checks off. Not tried: Kill Process, Show in Finder, the donation and GitHub links |
| ONLYOFFICE 9.4 | Chromium Embedded Framework and Objective-C | 1.380 (0.196) | Works | Its disk image installed; the start page; a document typed, saved as .docx and opened again; a spreadsheet with a formula saved as .xlsx and saved again over itself; a presentation saved as .pptx; moving between open documents in tabs | Run with no network, its update checks and usage reports off. Its recovery list fills up after forced quits. Not tried: its cloud and sign-in features, plugins, printing |
| ImHex 1.38.1 | Dear ImGui on GLFW with OpenGL 3; C++ with plugins and its own libc++ | 1.381 (0.197) | Works | Its disk image installed; its welcome tour; a PNG picture opened through the open dialog, its type found and its bytes read by its PNG pattern; the hex view coloured by the pattern; a byte read as every kind of number in the data inspector; the pattern tree | Run with no network, told not to contact its server. Its window draws its own title area, with no close, minimise and zoom buttons. On the first open the panels were empty until Restore default layout. Its C# scripting needs .NET, which is not here. Not tried: saving changes, its online features, plugins from its store |
| Synfig Studio 1.4.5 | C++ with GTK 3 drawn through Quartz, Pango's Core Text backend for text, a shell-script launcher | 1.395 (0.211) | Works | The app started from its official download; a circle drawn, moved between two waypoints in animation mode, saved as .sifz, opened again; the preview window played it; rendered to an animated GIF | Run with no network. Its C++ library needs the en_US.UTF-8 locale, which freemac generates. Not tried: sound, bones, plug-ins, video export |
| Freeplane 1.13.5 | Java, with its own OpenJDK 21 runtime; Swing drawn through Java's Mac toolkit on AppKit; OSGi bundles; Groovy scripting | 1.396 (0.212) | Works | The app started from its official download; a new map from its standard template, nodes typed with an accented word, saved as .mm, opened again from its Open dialog, quit and reopened with the map | Run with no network, update check and bug reports off. Not tried: scripting, export, its AI add-on (left off on purpose), printing |
| Tux Paint 0.9.35 | C with SDL 2, Pango for text, magic tools as plug-in libraries | 1.394 (0.210) | Works | Its disk image opened and the app started; painting in colours, lines, fill, penguin stamps, text with é, ÷ and ñ, the Blocks and Negative magic tools; saved, shown in the Open screen with its thumbnail, opened again and exported to Pictures; a clean quit after its confirmation | Run with no network. Printing says no printer is available, since none is set up. Not tried: slideshows, templates |
| OpenBoard 1.7.7 | Qt 6 and C++, windows drawn through Metal, Qt WebEngine for hints and web pages, Qt PDF for export | 1.393 (0.209) | Works | Its disk image opened and the app started; the hints shown; pens in three colours drawn on two pages, with the page list's thumbnails; Documents mode; the lesson exported as a two-page PDF; Preferences, with the update check unticked; a clean quit that saved its settings | Run with no network. Not tried: Web mode, Desktop mode, podcasts, the library's widgets |
| Sigil 2.8.6 | Qt 6 and C++, a Qt WebEngine preview, windows drawn through Metal, its own Python 3 for checks and plugins | 1.392 (0.208) | Works | Its archive unpacked and the app started; a chapter typed in the code view with the preview following as it changed; the book saved as an EPUB through the save dialog, which holds the chapter, styles, contents and navigation; the well-formed check finding no problems; Preferences | Run with no network. Not tried: plugins, the spell checker, the Book View, splitting and merging chapters |
| OpenToonz 1.7.1 | Qt 5 and C++ with OpenGL viewers; an installer package whose script unpacks the studio's shared files | 1.391 (0.207) | Works | Its installer package run, with its install script; the startup dialog; a new scene; brush strokes and a fill; a second frame; the scene saved and its drawings written; the Animation room with the Xsheet, Function Editor and Stage Schematic | Run with no network, as an ordinary user with the app in ~/Applications. No camera or scanner to capture from. Not tried: rendering to a movie, the Cleanup and Tasks rooms |
| Lite XL 2.1.8 | C and Lua, drawing its own window with SDL 3 (via sdl2-compat) shown through Metal | 1.390 (0.206) | Works | Its disk image installed; a folder named at launch opened as its project; a file opened from the tree, a line typed and saved; find; the command palette; the tree's context menu | Run with no network. Lite XL closes its find bar on Return, so a second Return types into the file. Not tried: plugins, the settings view |
| Pika 2.1.1 | Swift and SwiftUI built for macOS 14 with the macOS 15 SDK, Defaults settings, Metal compute background | 1.389 (0.205) | Works | Its disk image installed; foreground and background colours shown; the format switched between Hex, RGB, HSB, HSL and LAB from the toolbar, the readouts and toolbar changing together; a hex value typed in; Copy As from the ⋯ menu | Run with no network, update checks off. Long formats such as HSB and LAB wrap the foreground readout onto two lines. The format menu shows no section title or ⌘1 to ⌘5. Not tried: picking a colour from the screen, contrast checks |
| Qucs-S 26.2.0 | Qt 6, qucsator_rf simulator as a child process, tool apps in its bundle | 1.388 (0.204) | Works | An example schematic opened; an AC simulation run with gain and phase plotted; a capacitor changed and simulated again; saved; the filter design tool (an app in its bundle) made a Bessel filter that was pasted in and simulated; S-parameters plotted; a graph colour changed in Qt's colour dialog | Run with no network. No ngspice or Xyce in its download, so only its own qucsator_rf simulator was used. Its window opens small. A graph typed as dB(S[2,1]) in the diagram dialog shows <invalid>; S[2,1] itself plots, and dB() works in an Equation. Not tried: harmonic balance, digital simulation, printing |
| Blockbench 5.2.4 | Electron 43, WebGL (three.js) model and paint views | 1.387 (0.203), again 1.408 (0.224) | Works | A model opened from the desktop since 1.408 (it didn't open, and an Electron app started from the desktop stopped at once before); a new model; a cuboid added in the 3D view; saved as a .bbmodel; exported as an STL that was checked; a texture made, painted in Paint mode and saved as a PNG; the model reopened from the start screen with its texture | Run with no network, with its automatic updates and plugin updates turned off in its settings. Drawn in software, so the 3D view is slower than on a Mac with a graphics card. Not tried: animation, plugins, the Minecraft formats |
| Hugin 2019.2 | wxWidgets on Cocoa, OpenGL fast preview, OpenMP, a dozen Mac command-line helpers and a second app (PTBatcherGUI) | 1.386 (0.202) | Works | Its disk image's folder installed in Applications; two overlapping photos loaded; aligned with control points (cpfind) and the optimizer; the fast preview; a project saved; Create panorama sent it to PTBatcherGUI, which stitched it with nona and enblend into a TIFF that was checked | Run with no network. Its file dialog's multiple selection could not be tried here, so photos were added one at a time. Its main window opens small. Not tried: exposure stacks (HDR), masks, lens calibration |
| RawTherapee 5.13 | GTK 3 (gtkmm) for the Mac, lensfun, exiv2, LittleCMS, OpenMP; started through its own launcher | 1.385 (0.201) | Works | Installed in Applications; a folder of photos browsed as thumbnails; a JPEG opened in the Editor, exposure, contrast, saturation and black changed live; the result saved as a JPEG with its processing profile | Run with no network. Its launcher looks for some of its files in /Applications/RawTherapee.app, as on a Mac, so it belongs there. Not tried: raw files from a camera, the processing queue, lens profiles |
| PeaZip 10.7.0 | Free Pascal, Lazarus LCL Cocoa, 7-Zip helper | 1.384 (0.200) | Works | Its disk image installed; the file system browsed; a zip opened and browsed into its folders; its files extracted and checked against the originals; a new zip made from a folder and tested | Run with no network; it has no update check. The sidebar's icons are faint. Its create-archive screen shows scroll bars around its options. Not tried: other archive types, passwords, splitting, its settings |
| OpenSCAD 2021.01 | Qt 5, QScintilla editor, OpenGL 3D view, CGAL | 1.383 (0.199) | Works | Its disk image installed; an example opened from the welcome window; a model typed with completions, previewed (F5) and rendered (F6); saved as .scad; exported as STL | Run with no network; its update prompt answered "Don't Check". Its window opens at 800 by 600, so its panes are narrow. Not tried: the customizer's parameters, exporting other formats, its menus |
| SolveSpace 3.1 | C++ with its own Objective-C layer, OpenGL 3D view | 1.382 (0.198) | Works | Its disk image installed; a rectangle and a circle sketched, with constraints solved; each extruded into a solid; the isometric view; saved as .slvs and opened again | Run with no network. Its two windows open at the bottom left of the screen, over each other, as they do on a Mac with no saved places. Not tried: exporting meshes or drawings, its menus |
| Pencil2D 0.7.2 | Qt 5 (widgets, docks), its own ffmpeg for movie export | 1.374 (0.190) | Works | Its disk image installed; strokes drawn with the pencil; a second keyframe added; the animation played on a loop; a movie exported to H.264 by its bundled ffmpeg (checked with ffprobe); the project saved as .pclx and opened again from Open Recent | Run with no network; its update check never used. 0.7.0 opens with no room for its canvas until a panel edge is dragged, which 0.7.2 fixed in Pencil2D itself. Not tried: tablet pressure, sound, vector layers, GIF export, printing |
| Upscayl 2.15.0 | Electron (TypeScript, React), upscayl-bin (C++, ncnn on Vulkan through MoltenVK and Metal) | 1.370 (0.186) | Works | The welcome steps, choosing an image in the open panel, upscaling it 4x with Upscayl Standard, the before and after slider, Set Output Folder, a clean quit | Run with no network, with automatic updates and usage statistics left off. Upscaling runs on Ferry's Metal on the processor, so it is slow: about a minute for a 48x48 picture. Not tried: batch upscaling, the other models, custom models |
| Arduino IDE 2.3.6 | Electron (TypeScript, Eclipse Theia), Go (arduino-cli), each board package's own Mac tools (GCC for Arm, Python 3, picotool in C++) | 1.369 (0.185) | Works | The editor, Preferences, Save As; the Boards Manager installing the Raspberry Pi Pico package; Verify building Blink for the Pico into a .uf2 file; the Serial Monitor | Run with no network and with its update checks off. Arduino's download site isn't reachable from the test machine, so its board and library lists and its small tools were put in place from Arduino's GitHub releases, with a 64-bit ctags built from Arduino's source (its published one is 32-bit). Not tried: uploading to a board, the Library Manager's search, the Serial Plotter (it needs a connected board) |
| Ghostty 1.4.1 (tip build) | Zig (libghostty), Swift, AppKit, SwiftUI, Metal, Sparkle, universal build | 1.368 (0.184) | Works | A login shell in its window; the prompt, colours, bold and underline; typing; the app quitting when the shell exits | Its official tip build from GitHub was tried, as the test machine can't reach the site of its stable release. Its update check was turned off and it was run with no network. Metal draws in software here, about a tenth of a second a frame. Not tried: tabs, splits, the quick terminal, its settings |
| Clipy 1.4.2 | Swift, SwiftUI, SQLiteData and GRDB, Sharing, the Settings package, universal build | 1.367 (0.183) | Works | Its menu bar item; text copied in other apps listed in its History menu and put back on the clipboard when chosen; the snippet editor with folders and snippets; all eight Settings panes, the window sized to each | Its update check, crash reports and usage logs were turned off and it was run with no network. Its global shortcut isn't pressed (Ferry can't watch keys in other apps yet); a long checkbox label in the Menu pane runs past the window's edge |
| Vienna 3.10.8 | Objective-C and Swift, MMTabBarView, WebKit, universal build | 1.366 (0.182); again 1.403 | Works | Subscribing to a feed (a local test feed); its articles listed and read in WebKit; search across all articles; the filter bar; marking an article read and unread, with the unread count; the unread, flag and attachment columns; Command-Q | Its update check was turned off and it was run with no network, so online feeds and syncing weren't tried; the unread dot is drawn as a black template image (Vienna marks it as a template; how a Mac tints it in a cell-based table wasn't checked). Re-run in 1.403: it opens and lists articles again after a fix for a missing cell method, and the Last Update column now fits |
| GitUp 1.5.0 | Objective-C, GitUpKit with libgit2, universal build | 1.365 (0.181); again 1.404 | Works | Opens a repository folder; the map of its history, updated live; selecting a commit; Quick View with its diff; staging and committing; the commit menu; making and checking out a branch; a commit message wraps at the width of Quick View (1.404) | Its update check was turned off and it was run with no network, so fetch, pull and push weren't tried |
| MacPass 0.8.2 | Objective-C, KeePassKit, HNHUi, universal build | 1.364 (0.180) | Works | A new database saved as `.kdbx` with a master password; entries with title, username and password; the password generator; lock and unlock, reopening at the lock screen, a wrong password; search; copying username and password; the eye button; Command-Q | Its update check was turned off and it was run with no network; Autotype and its browser plug-in weren't tried |

**Swift in the download.** Ferry's package was meant to carry Swift's
runtime from 1.261, but the release's Swift build step failed, and every
release from 1.261 to 1.314 went out without it. In that time the apps
above with Swift in them worked only in tests, on machines that had the
runtime. 1.315 fixed the build step and stops a release when Swift's
runtime doesn't build, but GitHub refused to publish 1.315, so 1.316 is
the first download with Swift's runtime in it. Rectangle and Maccy were
opened from 1.316's Ferry package; no runs of the other Swift apps from
it are recorded here yet. Releases 1.296 to 1.299 also went out with no Ferry at all
(1.300 put it back).

**Firefox.** The Firefox row is Mozilla's Mac build run through Ferry.
Since 1.312 freemac also comes with Firefox for Linux, from Mozilla, as
its everyday browser. That one doesn't run through Ferry and isn't
counted here.

**Updates.** Apps that update themselves with Sparkle can now do it
(Hammerspoon 1.0 to 1.1.1, in 1.289), because Ferry checks code signatures
as Apple documents them. An app whose download isn't signed in a way Ferry
can verify is reported as unsigned, and Sparkle then refuses to update it
(Maccy says "Unable to Check For Updates"); that is kept on purpose, so
nothing installs an update Ferry can't check.

## Built from source with Ferry's recipes

These are built by scripts in `ferry/apps/` from their source at pinned
commits, with Ferry's SDK, and are not the apps' official downloads.

| App (version) | Status | What works | Missing or not tried |
| --- | --- | --- | --- |
| Flycut 1.9.6 | Works | Status menu, preferences, its global hotkey opens its bezel | Not re-run since 1.236 |
| Spectacle 1.2 | Works | Status menu of moves, preferences with shortcut recorders; its shortcuts move and size the focused window once the user allows it | Not re-run since 1.236 |
| ShiftIt 1.6.6 | Works | Its status menu of positions; moves other apps' windows through Wayfire once allowed | Not re-run since 1.236 |
| KeyCastr 0.9.18 | Partly | Starts, Sparkle's question, its status item | Seeing every key pressed in other apps, its main job, isn't possible on Wayland by design; with no compositor its clear window draws as a bar |
| MacPass 0.8.1 | Works | Welcome window; opens, unlocks and shows a KeePass database; creates one | Not re-run since 1.236 |
| MacDown 0.7.2 | Works | Renders Markdown in its preview, opens its preferences, its toolbar | Not re-run since 1.236 |
| Itsycal 0.29.0 | Works | The month with today ringed and the agenda of the coming days, on freemac's calendar | Its window appears a few seconds after the click (layout solved 22 times) |
| TomatoBar 3.6.1 | Works | As its official download above | |
| Sequel Pro 1.1.2 | Partly | Its connection window; Connect reaches the client library (no server was tried) | Its recipe was lost and must be rewritten; never connected to a real MySQL server |
| VLC 3.0.24 | Works | Plays video and sound in its window, subtitles, playlist, seeking, Preferences, MIDI files, its updater | Built from VideoLAN's source tarball; **installing VideoLAN's own disk image is untried**. Keychain, speech, CD and SecureTransport modules don't build. See `docs/ferry-notes/vlc.md` |
| OBS Studio 33 (own build) | Works | As the official download above, plus the camera sources built here | See `docs/ferry-notes/obs.md` |
| Gas Mask 0.8.6 (own build) | **Doesn't build** | | Its bundled Growl framework doesn't compile against Ferry's SDK (older Core Foundation and Carbon names such as `AliasHandle`), and it has Swift in it; the round was wound down in 1.232. Its official download runs instead (1.318, see "Official downloads") |

## The first apps, as of the M6 run (2026-11-23)

This table is a historical snapshot, kept as a record of where M6 left the
first nine apps on 2026-11-23. It is **out of date**: every app in it but
Gas Mask has run since (see the tables above). Hex Fiend in particular
has worked since 1.270 (in tests; from the download since 1.316, the
first with Swift's runtime in it). See its row under "Official downloads".

| App (version) | What it is | How far it gets | What stops it |
| --- | --- | --- | --- |
| [Hex Fiend](https://github.com/HexFiend/HexFiend) 2.18.1 | Hex editor | At M6, doesn't start. **Works since 1.270** | At M6, part of it is written in Swift (`libswiftCore.dylib`), a known limit. All 16 of its nibs (`NIBArchive`) load when tried on their own. Its gradients are in Ferry now, but that doesn't help while Swift is missing |
| [Flycut](https://github.com/TermiT/Flycut) 1.9.6 | Clipboard history (menu bar) | At the last run: starts, loads its main nib, sets up its defaults and bindings, registers its global hotkey (pressed on freemac's desktop from freemac 1.215), and opens its preferences nib | At the last run, `NSTabView` in its preferences nib, then `NSStatusBar` for its menu bar item. Both are in Ferry now (1.155 and 1.157). Its source also uses `NSDistributedNotificationCenter` and `NSRunningApplication`, which are in Ferry now (1.213): its notifications pass between Ferry programs on the session bus, and its other copies are found by bundle identifier. Its shortcut recorder's gradients and shadows are in Ferry now. (Not re-run since M7) |
| [KeyCastr](https://github.com/keycastr/keycastr) 0.9.18 | Shows the keys you press | At the last run: starts, loads its main nib (`NIBArchive`) | At the last run, `NSInvocation` and `NSMethodSignature` (forwarding), which came in (1.170). Its source also uses `NSAnimation`, which is in Ferry now (1.213), and `NSAppleScript`, which runs scripts through Ferry's own AppleScript since 1.326. Its key labels' shadow is in Ferry now and is drawn (1.213). It also needs to see every key pressed in other apps, which Wayland doesn't allow. (Not re-run since M7) |
| [ShiftIt](https://github.com/fikovnik/ShiftIt) 1.6.6 | Moves and resizes other apps' windows | **Runs**: starts, loads its nibs, asks whether it may use the Accessibility API (freemac asks the user once, as a Mac does), and waits in its event loop | At the last run, nothing visible, because its only window was a status bar item. `NSStatusBar` is in Ferry now (1.157). Moving other apps' windows works on freemac's desktop from freemac 1.215 (Ferry 0.41.0), once the user allows it, through the Accessibility API and Wayfire's IPC. (Not re-run since M7) |
| [Spectacle](https://github.com/eczarny/spectacle) 1.2 | Window tiling by shortcut | At the last run: starts, loads its nibs, registers its shortcuts (pressed on freemac's desktop from freemac 1.215) | At the last run, its Sparkle updater's check of its own code signature (`SecStaticCodeCreateWithPath`), which passes since (1.200). It also couldn't save its shortcuts file. From its source, its shortcut recorders now draw their gradient and their text shadow, and it also uses `NSTrackingArea`, which is in Ferry now (1.213), and `NSAppleScript`, which runs scripts through Ferry's own AppleScript since 1.326. Its shortcuts are pressed on freemac's desktop from freemac 1.215, and the Accessibility API is there too, once the user allows it, as for ShiftIt. (Not re-run since M7) |
| [MacPass](https://github.com/MacPass/MacPass) 0.8.1 | KeePass password manager | At the last run: starts; all 30 of its nibs (`NIBArchive`) load on their own | At the last run, the document classes, which came in 1.167. From its source, the next stop was its document window's split view controller (`MPDocumentSplitViewController`, built on `NSSplitViewController`), which was left out, and its preferences' tab view controller (`MPTabViewController`, on `NSTabViewController`). Both are in Ferry now, with `NSGradient` and `NSShadow`. Its source also uses `NSCollectionView`, `NSTrackingArea` and `NSMutableCharacterSet`, which are all in Ferry now (1.212 and 1.213). (Not re-run since M7) |
| [Gas Mask](https://github.com/2ndalpha/gasmask) 0.8.6 | Hosts-file editor (menu bar) | At the last run: starts (its Mac OS X 10.7 start-up format loads now), sends its log to a file, uses ICU's regular expressions (through RegexKitLite), watches network reachability, registers its hotkey, loads its preferences (an `NSUserDefaultsController` subclass) and its hosts lists, and sets up its main window | At the last run, `NSSplitView` in its main window (`positionOfDividerAtIndex:`). `NSSplitView` and `NSOutlineView`, its hosts list, are in Ferry now (1.155 and 1.159), as are its gradients and shadows. Its source also uses `NSTrackingArea` and `NSTextAttachment`, which are in Ferry now (1.213). (Not re-run since M7) |
| [MacDown](https://github.com/MacDownApp/macdown) 0.7.2 | Markdown editor | At the last run: starts, loads its main nib | At the last run, its Sparkle updater's assertion that the Mac's version file (`/System/Library/CoreServices/SystemVersion.plist`) exists. Ferry serves one since (1.200). It is built on `NSDocument` and on WebKit's older `WebView`, which are both in Ferry now (1.214), with the `WebFrameView` and DOM classes it also uses (1.217). (Not re-run since M7) |
| [Sequel Pro](https://github.com/sequelpro/sequelpro) 1.1.2 | MySQL client | Installed from its `.dmg` by Ferry's Installer; at the last run it started and loaded its main nib | At the last run, an array made with a nil object (`initWithObjects:count:`), most likely one of the classes it uses that Ferry didn't have being nil. Tables, outline and split views, the document classes, gradients and shadows are in Ferry now. From its source, the classes it was known to miss are all in Ferry now: WebKit's `WebView` came in 1.214. `NSRulerView`, which its line-number ruler is built on, came in 1.212, and `NSAnimation`, `NSTrackingArea` and `NSDistributedNotificationCenter` in 1.213. (Not re-run since M7) |

## Installers

Ferry's Installer (`ferry SomeApp.pkg` or `ferry SomeApp.dmg`, or a
double-click) shows a package's welcome, read-me and licence pages, then
installs for the user alone: apps to `~/Applications`, everything else to
`~/.local/share/ferry/root`. Install scripts and JavaScript checks are not
run, and it says so before installing.

| Installer | Kind | Result |
| --- | --- | --- |
| [MacPorts](https://www.macports.org/) 2.10.5 for macOS 13 | Flat `.pkg`, with JavaScript checks and install scripts | Every page shows (welcome, read-me and licence); 1,364 files install in under a second, the same files 7-Zip extracts. Its install scripts aren't run, and its absolute links (to `/opt/local/...`) point outside Ferry's folder, so the installed tools aren't usable as they are |
| [XQuartz](https://www.xquartz.org/) 2.8.5 | Flat `.pkg` (a 107 MB package holding 310 MB) | Installs in about 1.5 seconds: `XQuartz.app` to Applications, 349 MB of libraries and tools into Ferry's folder. Running XQuartz itself wasn't tried |
| Sequel Pro 1.1.2 | Disk image (`.dmg`) holding the app | The app is copied to Applications; "Open Sequel Pro" on the last page starts it through Ferry |

## What M6 changed to get this far

Before M6, every one of these apps stopped at once: each links a system
framework Ferry doesn't have (Carbon, IOKit, Security, WebKit, Quartz...).

- A missing system framework or `/usr/lib` library no longer stops the
  program: Ferry says which and carries on. A call into it stops the
  program with that call's name; a missing Objective-C class is nil (as a
  weakly linked class missing from an older macOS is); a class of the
  app's own built on a missing class is left out, with its name; a missing
  string constant (`NS...Notification`, `NS...Key`, `kAX...`) holds its
  own name.
- Grand Central Dispatch (`dispatch_async`, `dispatch_once`, queues,
  groups, semaphores, timers), which every app here uses.
- Libraries built before Mac OS X 10.6 (relocation entries instead of
  `LC_DYLD_INFO`, and the message references of that era's compilers).
- Nibs in the `NIBArchive` form.
- Smaller pieces the apps hit: key paths, `NSValueTransformer`, Cocoa
  bindings (at M6 set once and not kept up to date; they follow values since
  the work after M7 and write edits back from (1.184)), `NSUserDefaults` through
  key-value coding, `+[NSValue valueWithNonretainedObject:]`,
  `-[NSDictionary initWithContentsOfFile:]`, `atexit`, a control's
  `formatter` (applied from (1.184)).

## What M7 changed

- `NSImage` and image views, so the apps' icons and button images load.
- `@try`/`@catch`/`@finally`: exceptions are caught as on a Mac, and one
  left uncaught in the event loop is reported and the app carries on. Only
  frames of Mac code can be unwound: an exception thrown through a Linux
  library's frame (a GTK callback, say) is treated as uncaught.
- `NSWindowController` and `NSViewController`.
- The clipboard, Open and Save panels, drag and drop onto views, the
  app's icon in the dock, and backing-scale conversions.
- A missing `...Type` constant (Flycut's `NSStringPboardType` was one)
  now holds its own name, like the other missing string constants, instead
  of pointing at a stub.

## What changed after M7

Trying more apps, and an installer, filled these gaps:

- **The Installer**, and `ferry` given an app bundle (`ferry Foo.app`) or
  an installer.
- **Views**: scroll views (with scrollers, clip views, wheel and
  autoscrolling), text views (editing, selection, the keyboard's standard
  commands, copy and paste, RTF and simple HTML in and out), progress
  indicators, boxes.
- **Key-value observing**, so Cocoa bindings now follow the values they
  are bound to; `NSUserDefaultsController`; cancelling delayed performs.
- **Libraries from this system**: zlib, bzip2, xz, libxml2, SQLite and ICU
  (Gas Mask's regular expressions).
- **Carbon and Accessibility answers**: keyboard layouts have no Mac layout data, which is how a Mac answers when it isn't available. From freemac 1.215, global hotkeys are pressed on freemac's desktop (accepted but never pressed elsewhere), and the Accessibility API is trusted once the user allows the app. SystemConfiguration's network reachability
  (always reachable). This let Flycut, Spectacle, ShiftIt and Gas Mask go on.
- **Smaller pieces**: `CFPreferences`, `OSSpinLock` and `OSAtomic`,
  `os_unfair_lock`, the old garbage collector's write barriers, the
  Services menu's provider, paragraph styles in nibs, content borders,
  cell background styles, `URLByResolvingSymlinksInPath`,
  `CFStringGetCharacters`.
- **Two crashes fixed**: a message to a class Ferry left out could crash
  instead of being reported (older linkers leave different values in a
  class's cache words), and a program that redirected its stderr to a file
  it couldn't open closed the stream Ferry reports on.

### Tab views and split views (1.155)

`NSTabView` (with `NSTabViewItem`) and `NSSplitView` are in Ferry now, read
from nibs in both formats, with their delegates, drawing, mouse and keyboard
handling, and split views' saved positions. They are what stopped Flycut and
Gas Mask. The apps have not been run again since (running downloaded apps
isn't done on the machine that builds freemac), so the table above still
shows where they stopped before; Flycut's next known need is `NSStatusBar`,
and Gas Mask's is `NSOutlineView`.

Ferry's package is now attached to every freemac release.

### Menu bar items (1.157)

`NSStatusBar` and `NSStatusItem` are in Ferry now: an item appears in
freemac's menu bar (over StatusNotifierItem, which Topline has read since
1.156), with its image or title drawn by Ferry and its menu read as it opens.
That was Flycut's next known need, and the only window ShiftIt has; Spectacle
and Gas Mask use one too. The apps haven't been run again here, for the reason
above. Mac programs expect SSSE3, which every Intel Mac had; Ferry now says
so plainly on a processor without it, where a program would otherwise stop
with "Illegal instruction".

### Table views and outline views (1.159)

`NSTableView` and `NSOutlineView` are in Ferry now, with `NSTableColumn`,
`NSTableHeaderView`, `NSTableRowView` and `NSTableCellView`: cell-based and
view-based tables (cell views made from a nib's prototypes and reused as
rows scroll), columns that are resized by dragging the header or follow the
table's width, alternating rows and grid lines, selection by mouse and
keyboard with the delegate's say, sorting from the header with Ferry's own
sort arrow, and the source list's rounded selection. Outline views open and
close items by their chevrons, the arrow keys or code. Scroll views now
keep a table's header above its rows. Both are read from nibs. They were Gas
Mask's next known need and are most likely Sequel Pro's; the apps haven't
been run again here, for the reason above. Foundation gained `NSIndexSet`
and `NSSortDescriptor` for them. Not done yet: dragging rows and columns,
type-to-select, saved column widths, and animations (rows change at once).
(Editing text in a table's cells came in (1.178).)

### Pop-up buttons, segmented controls, search fields, stack views and toolbars (1.164)

`NSPopUpButton`, `NSSegmentedControl`, `NSSearchField`, `NSStackView` and
`NSToolbar` are in Ferry now, with their cells and `NSToolbarItem`, all
read from nibs and drawn by Ferry's own code to look like a current Mac's.
A pop-up button's menu opens inside the window, the chosen item lined up
over the button (a pull-down list's opens below it), and is worked by the
mouse, the arrow keys, Return, Escape and typing; the menu's delegate is
asked before it opens and items are enabled by their targets as in the
menu bar. Segmented controls select one, any or momentarily, with segment
menus and the four distributions. Search fields search as the user types
(after a pause, or at once) or on Return, with the clear button, Escape
and recent searches kept in the user defaults. Stack views lay out rows
and columns by hand (Ferry has no Auto Layout) from their views' intrinsic
sizes, with the gravity areas, every distribution and alignment, hidden
and detached views and visibility priorities. A window's toolbar is drawn
under the desktop's title bar in the same colour; the window grows by it
as on a Mac, its items are validated as events come, and those that don't
fit go in a chevron's menu. Pop-up buttons and segmented controls take the
keyboard focus when full keyboard access is on (the `AppleKeyboardUIMode`
default). Every app's nibs use some of these; the apps haven't been run
again here, for the reason above. Not done yet: menus can't reach past the
window, submenus in a pop-up button's menu, key equivalents shown in it,
customizing a toolbar (the sheet), dragging the window by its toolbar, and
`NSToolbarItemGroup` beyond showing its parts. The nib keys these classes
read are the names published descriptions of the format give; a nib that
names something differently loads with the default.

### Documents, alerts and the workspace (1.167)

`NSDocument`, `NSDocumentController` and the document side of
`NSWindowController` are in Ferry now, written from Apple's documentation
of the document architecture. The types come from the Info.plist's
`CFBundleDocumentTypes` (`LSItemContentTypes` or `CFBundleTypeName`, the
extensions from `CFBundleTypeExtensions` or the app's type declarations,
the role and `NSDocumentClass`); New, Open (through the Open panel), Save,
Save As, Save To, Revert and Duplicate work, and so do the File menu's
actions and their validation. A document reads and writes its file as a
URL, a file wrapper (a package) or data, each calling the next as
documented, and the calls of Mac OS X 10.3 when a class overrides those
instead; saving writes beside the file and then moves it into place. The
change count follows the undo manager (`NSUndoManager` is new in
Foundation, with the selector and block forms) and the window shows the
edited dot. Closing an edited document asks Save, Cancel or Don't Save in a
sheet, and quitting with several asks to review them first; the app's
delegate may answer `NSTerminateLater`. The Recent Documents list is kept
in the user defaults (and given to the desktop's recent files) and fills
the Open Recent menu. The first document controller made is the shared
one, so an app's own subclass in its main nib (MacPass has one) is used.
Files named on the command line open at launch, else an untitled document
when the app wants one. Left out: versions, and renaming, moving and
locking from the title bar. Printing came in
(1.206). (`prepareWithInvocationTarget:` answered nil until Ferry had
`NSInvocation`; it works from (1.170). Autosaving came in (1.178).)

`NSAlert` draws as a current Mac's alert: the app's icon (the caution sign
for a critical alert), the message in bold, the informative text, an
accessory view and the suppression check box, then one to three or more
buttons; the first answers Return, Cancel answers Escape and Don't Save
Command-D. `runModal` runs a nested event loop, and
`beginSheetModalForWindow:` shows it as a sheet: sheets (any window's, and
the old `beginSheet:modalForWindow:...` call) hang inside their window
under its title bar and toolbar, queue one after another, and keep the
window from closing while they are up. `presentError:` goes up the
responder chain to an alert, and the `NSRunAlertPanel` family is there.
With no display, `FERRY_ALERT_ANSWER` (a button's title or number) answers
alerts, for scripted runs.

`NSWorkspace` opens web addresses, files and folders ("show in Finder"
opens the folder) through the desktop's own launcher, `gio open` or
`xdg-open`, started with the address as its one argument and no shell;
that is the only way Ferry starts anything outside itself, so another Mac
app is never launched. Icons come from the desktop's icon theme (an app
bundle shows its own), apps are found by bundle identifier or name only
when they are this app or in `~/Applications` and `/Applications`, and the
workspace's notifications are all defined, though nothing on Linux posts
sleep, wake or launch ones.

### Invocations, forwarding, JSON and dates ((1.170), Ferry 0.14.0)

`NSInvocation` and `NSMethodSignature` call any method from its type
encoding, laying out integers, pointers, objects, floating-point numbers,
`long double`, and small and large structs as the x86-64 calling
convention does, and read the result back. A message an object doesn't
answer now goes, as on a Mac, to `forwardingTargetForSelector:`, then to
`methodSignatureForSelector:` and `forwardInvocation:` (`NSProxy` is new,
for proxies that catch and re-send messages), and only then to
`doesNotRecognizeSelector:`, which stops the program with the same message
as before. KeyCastr needed this, and `NSUndoManager`'s
`prepareWithInvocationTarget:` is built on it. `NSJSONSerialization` reads
and writes JSON with the usual options (not JSON5). `NSDateFormatter`
writes and reads Unicode date patterns and the standard styles in English
(United States) for every locale, with `NSTimeZone` reading this system's
time zone database and an `NSLocale` that knows identifiers only.

### Calendars and number formatters ((1.173), Ferry 0.15.0)

`NSCalendar` (Gregorian and ISO 8601) and `NSDateComponents` split dates
into components in any time zone and build them back, add components,
count the difference between two dates, find starts of days and other
units across daylight saving changes, and look for the next date that
matches components, as Apple documents them. `NSNumberFormatter` writes
and reads numbers in every style (decimal, percent, currency and its
accounting, ISO code and plural forms, scientific, spell-out, ordinal) with
digits, rounding modes, grouping, padding and patterns;
`NSISO8601DateFormatter` writes and reads ISO 8601 dates with its format
options; `NSDateFormatter` now does relative formatting ("Today at 3:05
PM"); and `NSDateComponentsFormatter` and `NSByteCountFormatter` write
durations and file sizes. All of it is English (United States) for every
locale; a locale's country only picks the default currency. None of the
nine apps has been run again since.

### Editing in tables and autosaving ((1.178), Ferry 0.16.0)

Table and outline views edit text cells in place: a double click on an
editable cell of a selected row, Return on the selected row, or
`editColumn:row:withEvent:select:` starts it, Tab and Shift-Tab move to
the next or previous editable cell (selecting its row), Return or a click
elsewhere ends it and Escape gives it up. In a cell-based table a field is
laid over the cell, the delegate's `tableView:shouldEditTableColumn:row:`
(or the outline's `outlineView:shouldEditTableColumn:item:`) is asked
first, the data source gets the new string through
`tableView:setObjectValue:forTableColumn:row:` (or by item), and the
delegate hears `controlTextDidEndEditing:` with the `NSTextMovement`; in a
view-based table the cell view's own text field is edited and its action
sent to its target. `editedRow` and `editedColumn` say which cell is being
edited. A document class whose `autosavesInPlace` answers YES is now
autosaved `autosavingDelay` seconds after a change, over its own file (or,
untitled, into Autosave Information), stays edited until it's saved, closes
without asking, and gets Revert To > Last Saved Version, which puts back
the file as it was last saved. Versions (Browse All Versions) are still
left out. None of the nine apps has been run again since.

### Key-value observing, bindings and formatters ((1.184), Ferry 0.17.0)

Key-value observing is now automatic: the first observer of an object
moves it to a hidden subclass (`NSKVONotifying_` and the class's name,
while `class` still answers the original) whose setters announce the
change, so a class's own setter called directly notifies its observers.
Dependent keys (`keyPathsForValuesAffectingValueForKey:` and
`keyPathsForValuesAffecting<Key>`) are followed, the Prior, Initial, Old
and New options work, and `mutableArrayValueForKey:` reports insertions,
removals and replacements with their indexes. Cocoa bindings now go both
ways: text fields, buttons, pop-up buttons and sliders write the user's
edits back to the key path they're bound to (text fields when the editing
ends, or as it is typed with `NSContinuouslyUpdatesValue`), bindings made
in nibs (`NSNibBindingConnector`) are made when the nib loads, and
`NSObjectController` (`selection.*`) and `NSUserDefaultsController`
(`values.*`) are there. The null placeholder and the `NSNegateBoolean`,
`NSIsNil` and `NSIsNotNil` transformers are applied. `NSSlider` is new.
A control's or cell's `formatter` now shows the value, reads what the user
typed, refuses keystrokes it can't take and beeps (asking the delegate's
`control:didFailToFormatString:errorDescription:`), and a cell-based
table's column cell formatter is used when its cells are edited. Array
and tree controllers aren't done yet. None of the nine apps has been run
again since.

### Array controllers and table bindings ((1.188), Ferry 0.18.0)

`NSArrayController` is in. It holds an array (or a set), set with
`setContent:` or bound with `contentArray` or `contentSet`, and shows it
in `arrangedObjects`, filtered by `filterPredicate` and sorted by
`sortDescriptors`. `selection.someKey` reads and writes the key of every
selected object: their one value, or `NSMultipleValuesMarker` when they
disagree. Adding, inserting and removing change the bound array through
its owner's accessors, so the owner hears of each change. The `add:`,
`insert:` and `remove:` actions are carried out on the run loop's next
turn, and `NSObjectController`'s `add:` and `remove:` now are too, as
Apple documents. `avoidsEmptySelection`, `preservesSelection`,
`selectsInsertedObjects`, `clearsFilterPredicateOnInsertion` and
`automaticallyRearrangesObjects` are honoured.

A table column's `value` bound to `arrangedObjects.key` shows that key of
each arranged object. The table's `content`, `selectionIndexes` and
`sortDescriptors` are then bound to the same controller, so a click on a
row selects in the controller, and a click on a column's title sorts the
controller's objects. A cell edited in place sets the key on its row's
object. Underneath, `mutableSetValueForKey:` and the set mutation kinds of
key-value observing are in. So are the collection operators in key paths
(`@count`, `@sum`, `@avg`, `@min`, `@max` and the unions), and `NSPredicate` for filtering (with expressions and `MATCHES` from freemac 1.211, Ferry 0.37.0). Removing an observer that isn't
registered now raises, as on a Mac.

None of the nine apps has been run again with these.

### Tree controllers and outline bindings ((1.190), Ferry 0.19.0)

`NSTreeController` is in, with `NSTreeNode` and `NSIndexPath`. It holds a
tree of objects, read through `childrenKeyPath` (an array or a set of
children), with `leafKeyPath` or `countKeyPath` saying which objects are
leaves. Its `arrangedObjects` is a tree of `NSTreeNode`s, each holding
one of the objects, sorted level by level by `sortDescriptors`. The
selection is a list of index paths (`selectionIndexPaths`), and
`selectedObjects`, `selectedNodes` and `selection.someKey` follow it.
Inserting, removing and moving at index paths change the children
through each parent's accessors, so the model hears of each change. The
`add:`, `insert:`, `addChild:`, `insertChild:` and `remove:` actions are
carried out on the run loop's next turn. When the model changes its
children, the tree is arranged again and the nodes that are still there
are kept.

An outline view column's `value` bound to `arrangedObjects.key` of a tree
controller shows that key of each node's object. The outline's `content`,
`selectionIndexPaths` and `sortDescriptors` are then bound to the same
controller. Opening and closing rows works as with a data source, a
click selects in the controller, a node the controller selects is shown
with its parents opened, and a click on a column's title sorts the tree.
A cell edited in place sets the key on its node's object.

A table or outline column's `editable` and `enabled` bindings are now
read for each row's object, so some rows can be locked or greyed. An
edited cell is written back only when its controller is editable. With
`NSConditionallySetsEditable` set to NO, the column's own editability
decides.

`NSDictionaryController` is in too. It shows a dictionary as key-value
pairs sorted by key, with included, excluded and localized keys. A
pair's changed key or value is written back to the dictionary, and `add:`
makes a pair with a new key.

These were written from Apple's documentation and not compared with a
Mac; `docs/ferry-gui.md` lists what a Mac would settle. None of the nine
apps has been run again with these.

### Controllers from nibs, cell views and validation ((1.191), Ferry 0.20.0)

`NSArrayController`, `NSTreeController`, `NSObjectController` and
`NSDictionaryController` now load from nibs with their settings: the
object class, editable, preparing content, the selection options, the
tree's key paths, and the dictionary's initial, included, excluded and
localized keys. The binding connectors in the nib bind them to File's
Owner and bind tables, outlines and fields to them, so a nib that shows a
controller's objects in a table works with no code. Apple doesn't
document a compiled nib's keys, so the controllers' keys are a guess
after Interface Builder's names; `docs/ferry-gui.md` lists them.

A view-based table or outline whose content is bound and whose delegate
makes no views makes its cell views from the nib's prototypes. Each cell
view's `objectValue` is its row's object (in an outline, the node's
represented object), and a field or check box in it bound to
`objectValue.key` shows that key and writes the user's edits back.

Bindings now validate. With `NSValidatesImmediately`, a value is checked
with the model's `validate<Key>:error:` before it is written: a refused
value isn't written, its error is presented, and the control shows the
model's value again; a value the method changes is written changed.
`NSRaisesForNotApplicableKeys` is followed. A bound control is disabled,
or a bound text field made uneditable, when there is nothing to edit: no
selection, a controller that isn't editable, or several values when
`NSAllowsEditingMultipleValuesSelection` is NO. The array controller
takes `NSDeletesObjectsOnRemove`, `NSSelectsAllWhenSettingContent` and
`NSHandlesContentAsCompoundValue` (for example a list in the user
defaults, set whole each time).

These were written from Apple's documentation and not compared with a
Mac, and no nib saved by Interface Builder was tried: the tests write
their nibs with Ferry's own keyed archiver. None of the nine apps has been
run again with these.

### Tasks, pipes, regular expressions, scanners, XML and operations ((1.194), Ferry 0.21.0)

`NSTask`, `NSPipe` and `NSFileHandle` are in. A task is a child process:
the program an app names (`/bin/sh`, `/usr/bin/env`, `/usr/bin/git`) is
this system's program of that name, and a Mac program, such as a helper
tool inside an app bundle, is run through Ferry. Arguments, environment,
working directory, standard input, output and error (pipes, file handles
or inherited), `terminationHandler`, `NSTaskDidTerminateNotification`,
`waitUntilExit`, `terminate`, `interrupt` and the exit status and reason
all work. File handles read and write files and pipes, at once or in the
background (`readInBackgroundAndNotify`,
`readToEndOfFileInBackgroundAndNotify`,
`waitForDataInBackgroundAndNotify`, `readabilityHandler`), with the
notifications arriving from the run loop.

`NSRegularExpression` matches with this system's ICU, which is what a Mac
uses, so patterns behave the same: options, capture groups and named
groups, `enumerateMatchesInString:` and the other searches, templates
(`$1`, `${name}`) in replacements, and `NSString`'s
`rangeOfString:options:` and replacing with `NSRegularExpressionSearch`.
`NSScanner` reads numbers (decimal, hexadecimal, floating point) and words
out of a string. `NSXMLParser` parses with this system's libxml2, also
what a Mac uses, and tells its delegate of elements, attributes, text,
CDATA, comments, processing instructions, entity declarations and, with
namespace processing on, namespaces and prefixes; errors come with
libxml2's codes and line numbers.

`NSOperationQueue` runs `NSBlockOperation`s, `NSInvocationOperation`s and
operations of an app's own, with dependencies, priorities, cancelling,
completion blocks, suspending and barriers, on Ferry's one thread. The
locks (`NSLock`, `NSRecursiveLock`, `NSCondition`, `NSConditionLock`)
are there so code written for threads runs; on one thread a lock only
has to wait for work queued on the run loop. `NSCache` and `NSProgress`
are in too.

These were written from Apple's documentation and not compared with a
Mac; `docs/ferry-gui.md` lists what a Mac would settle. None of the nine
apps has been run again with these.

### Steppers, date pickers, combo boxes, colour wells, popovers, path controls, sounds and token fields (freemac 1.195, Ferry 0.22.0)

`NSStepper`, `NSLevelIndicator`, `NSColorWell`, `NSColorPanel`,
`NSDatePicker`, `NSComboBox`, `NSPopover`, `NSPathControl`, `NSSound` and
`NSTokenField` are in Ferry now, with their cells, all read from nibs and
drawn by Ferry's own code in freemac's look. Steppers step by click, the
arrow keys and holding the mouse down. Level indicators draw the
continuous, discrete, relevancy and rating styles with tick marks, and can
be set by the mouse and keys when editable. A colour well opens the shared
colour panel (GTK's colour chooser on a display) and sends `changeColor:`
when a colour is chosen. Date pickers show their parts in the user's
locale's order, are typed into and stepped part by part, keep within their
limits and ask their delegate; the graphical style shows a month calendar
(with ranges) and a clock, and a text picker can open its calendar in a
popover. Combo boxes take their items or a data source, complete what is
typed and open their list inside the window. Popovers open beside a
rectangle in the window, on the side with room, and close as their
behaviour says; view controllers can be presented as popovers. Path
controls show a file's folders (or a web address's parts) with icons, in
the standard, navigation-bar and pop-up styles. `NSSound` plays through
`pw-play`, `paplay` or `aplay`, whichever is there, and `soundNamed:` finds
the Mac's alert sounds' names in freemac's own sounds in
`/usr/share/sounds/freemac`. Token fields turn what is typed into tokens at
commas. Not done yet: detaching popovers, dragging files onto path
controls, the token field's completion list, setting the clock by its
hands, and time zones read from nibs.

### URL loading (freemac 1.196, Ferry 0.23.0)

Programs can now load http and https URLs. They can use `NSURLSession`
(data, upload and download tasks, with completion handlers or delegates),
`NSURLConnection` (synchronous, asynchronous and with a delegate),
`NSURLRequest`, `NSMutableURLRequest` and `NSHTTPURLResponse`, and
`NSData`'s and `NSString`'s `...ContentsOfURL:` for web addresses.
Failures come back as `NSError`s in `NSURLErrorDomain` with the usual
codes. The transfers use this system's libcurl (`libcurl4`). It is opened
only when a program first loads a URL, so programs that don't use the
network are unaffected. Ferry has one thread. Transfers progress, and
handlers and delegate messages run, while the program runs its run loop
(as any AppKit app does) or waits in dispatch. That covers the usual
patterns: an update check at launch, fetching a feed or JSON, and
downloading a file. Not yet supported:
- cookies, the URL cache, authentication challenges and redirect
  callbacks;
- background sessions, WebSockets and resume data;
- Mac programs that bundle or link libcurl themselves.

### XML documents (freemac 1.197, Ferry 0.24.0)

`NSXMLDocument` reads a document into a tree of `NSXMLNode`s
(`NSXMLElement`, attributes, namespaces, text, comments, processing
instructions, and an `NSXMLDTD` with its declarations), with this
system's libxml2 as a Mac's does. The tree is made of Objective-C objects,
so an app can walk it, change it (insert, remove and replace children,
attributes and namespaces, set values, detach and copy nodes), search it
with `nodesForXPath:error:` (libxml2's XPath, on a copy of the tree made
again after each change) and write it out again with `XMLString`,
`XMLData` (UTF-8, UTF-16, ISO-8859-1 or US-ASCII) or pretty printed, or as
canonical XML. Documents come from strings, data or files; errors come
with libxml2's codes and line numbers, and `NSXMLDocumentValidate`
checks a document against its DTD. XQuery, XSLT and HTML documents are
left out. This was written from Apple's documentation and not compared
with a Mac; `docs/ferry-gui.md` lists what a Mac would settle. None of
the apps that use `NSXMLDocument` has been run again with it.

### Core Animation basics (freemac 1.198, Ferry 0.25.0)

Ferry has a QuartzCore.framework now, so apps that link it load. It is
written from Apple's documentation. A `CALayer` has its geometry (bounds,
position, anchor point, frame, transform and the `CATransform3D`
functions), a tree of sublayers, and the drawing an AppKit app uses:
background colour, border, rounded corners, opacity, hidden,
`masksToBounds`, `zPosition`, an image as its contents with the contents
gravities, and the delegate's `drawLayer:inContext:` and `displayLayer:`
after `setNeedsDisplay`. A subclass can add `@dynamic` properties, which
animate. `CAShapeLayer`, `CAGradientLayer` (axial and radial) and
`CATextLayer` draw too. Changes inside a `CATransaction` animate implicitly
over its duration, unless actions are disabled, and its completion block
runs when they are all done. `CABasicAnimation`, `CAKeyframeAnimation`,
`CASpringAnimation` and `CAAnimationGroup` run with the documented timing
(begin time, speed, repeats, autoreverse, fill modes and the named timing
functions). A timer on the main run loop steps them, and the delegate is
told when each starts and stops. An NSView gets a backing layer from
`makeBackingLayer` when it wants one, keeps it in step with its frame,
alpha and hidden state, and draws it with the view: the layer's background
and border around the view's `drawRect:` (or `updateLayer`), and its
sublayers above. A layer set with `setLayer:` first is hosted.
`NSAnimationContext` groups and a view's `animator` animate `frame`,
`bounds` and `alphaValue`. Left out: shadows, masks, filters, transitions,
3D perspective, and views' layers joined into one tree.

### Redirects, authentication, cookies and the URL cache (freemac 1.199, Ferry 0.26.0)

URL loading now does what a Mac does between the request and the answer.
Redirects are followed one at a time, and a delegate can follow, change
or refuse each one (`URLSession:task:willPerformHTTPRedirection:...` and
`connection:willSendRequest:redirectResponse:`); `currentRequest` follows
them. A 401 is answered with HTTP Basic or Digest: the delegate is asked
(`URLSession:task:didReceiveChallenge:...`,
`connection:willSendRequestForAuthenticationChallenge:` and the older
pair), and otherwise the URL's own user and password or a credential in
`NSURLCredentialStorage` is used. Before connecting to an https server,
a delegate can accept a certificate the system doesn't trust; otherwise
libcurl checks it as before. Cookies are kept in `NSHTTPCookieStorage`,
sent with each request and saved, the lasting ones, to a file beside the
program's preferences. Responses are kept in `NSURLCache`, in memory and
on disk, reused while fresh, revalidated with `ETag` and
`Last-Modified`, and the request cache policies are honoured. `data:`
URLs load too. Ephemeral sessions keep their cookies, credentials and
cache to themselves. Not yet supported:
- proxy authentication, NTLM, Kerberos and client certificates;
- a keychain: credentials last only while the program runs;
- looking inside a server's certificate (there is no Security framework);
- background sessions, WebSockets and resume data.

### Security and CommonCrypto (freemac 1.200, Ferry 0.27.0)

Apps that link the Security framework now load, and the calls they make
most work. `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate` and
`SecItemDelete` keep generic and internet passwords for the user in
`~/.local/share/ferry/keychain` (a folder only the user can open), with the
common attributes, the return types and match limits, and the documented
status codes; the older `SecKeychainAddGenericPassword`,
`SecKeychainFindGenericPassword` and their internet-password twins use the
same items. Secrets in that file are encrypted with a key kept beside them,
which protects against casual reading only, not against anyone or anything
that can read the user's files. Code signing gets one plain answer: an
app's check of its own signature passes, and everything else reads as
unsigned (Ferry can't check Apple's signatures; `FERRY_VERBOSE=1` says so).
`SecTrust` checks certificates with this system's OpenSSL against its
certificate authorities, including the server trust a URL session's
delegate is asked about. CommonCrypto (in libSystem) has the MD5, SHA-1
and SHA-2 digests, HMAC, PBKDF2 and random bytes of its own, and AES
(ECB, CBC with PKCS#7 padding, CTR) through OpenSSL. The macOS version is
now one answer everywhere: 14.7 in `SystemVersion.plist`, `NSProcessInfo`,
`Gestalt` and `uname` (Darwin 23.6.0).

### System queries and loading code (freemac 1.201, Ferry 0.28.0)

Apps that ask the system about itself, or load code while they run, now
get answers. `sysctl`, `sysctlbyname` and `sysctlnametomib` serve the
kernel and hardware names apps read most (`kern.osproductversion` 14.7,
`kern.osversion` 23H124, `kern.osrelease` 23.6.0, `hw.ncpu`, `hw.memsize`,
`hw.model`, `machdep.cpu.brand_string` and others), with the documented
size, `ENOMEM` and `ENOENT` rules, and `kinfo_proc` for a process,
including `P_TRACED`, which apps check to see whether they are being
debugged. `proc_pidpath`, `host_statistics64`, `host_info`, `task_info` and
`getattrlist` (common, folder and file attributes) answer from Linux, and
`NSProcessInfo`'s processor and memory figures are `sysctl`'s. `dlopen`,
`dlsym`, `dlclose`, `dlerror` and `dladdr` work on Mac libraries and
bundles found by path, `@rpath`, `@executable_path` or `@loader_path`, on
the system frameworks Ferry provides by their Mac paths, and with the
special handles `RTLD_DEFAULT`, `RTLD_SELF`, `RTLD_NEXT` and
`RTLD_MAIN_ONLY`. `NSBundle`'s `load` and `principalClass` and CFBundle's
`CFBundleGetFunctionPointerForName` load plug-in bundles, and a plug-in's
classes find their own bundle. `@available` checks, and compiler-rt's
`_availability_version_check`, answer for macOS 14.7, as `NSProcessInfo`
does. Code loaded with `dlopen` stays loaded, and process listings,
volume attributes and most Mach statistics flavors are left out.

### Threads (freemac 1.202, Ferry 0.29.0)

Mac programs now run on real threads. `NSThread` starts them
(`detachNewThreadSelector:toTarget:withObject:`,
`detachNewThreadWithBlock:`, `initWithTarget:selector:object:` and
`initWithBlock:` with `start`) and answers about them (`currentThread`,
`mainThread`, `isMainThread`, a thread's dictionary, name, stack size and
quality of service, whether it is executing, finished or cancelled). A
thread can sleep, exit and be cancelled, and the will-exit and
will-become-multithreaded notifications are posted. Each thread has its
own run loop and autorelease pools, so `performSelectorOnMainThread:`,
`performSelector:onThread:`, `performSelectorInBackground:` and a run
loop's `performBlock:` deliver work to the thread named. `NSLock`,
`NSRecursiveLock`, `NSCondition`, `NSConditionLock`, `@synchronized`,
`OSSpinLock` and `os_unfair_lock` are real locks on this system's
pthreads, and the pthread calls Mac programs import are there, keeping
the Mac's static initialisers and numbers. Dispatch's global queues run on
a pool of worker threads; serial queues keep their order, and
`dispatch_sync`, groups, semaphores, barriers, `dispatch_after` and
`dispatch_apply` work between threads. The main queue runs only on the
main thread, from its run loop. `NSOperationQueue` runs operations at the
same time, up to its `maxConcurrentOperationCount`; its main queue stays on
the main thread. The Objective-C runtime (method caches, class set-up,
retain and release, weak references, associated objects, `+initialize`)
and Foundation's shared tables are safe to use from many threads. URL
transfers move on a thread of their own, and so does the rest of URL
loading: redirects, authentication challenges and server trust, cookies
and the URL cache are handled there under the network's lock, and a
delegate's answers to them may come later and from any thread. The shared
cookie storage (and its file), each credential storage and each URL cache
(its memory part and its files) keep their contents under a lock of their
own, so programs may use them from any thread too, and the libraries Ferry
opens for the network and for cryptography (libcurl, libcrypto, libssl)
are opened once whichever thread asks first. A task's exit and its file
handles' handlers are watched from a dispatch queue, so completion
handlers, termination handlers and readability handlers run on background
threads as on a Mac. AppKit is still for the main thread only; Ferry warns
once if it is used from another. Where a Mac would hang for ever (a lock
taken twice, `dispatch_sync` onto the current queue, the main thread
waiting for something nothing can do) Ferry stops the program with a
message instead. This was written from Apple's documentation and not
compared with a Mac; `docs/ferry-gui.md` lists what a Mac would settle.
Left out: `NSDistributedLock`, call stack symbols, dispatch sources for
files and Mach ports (those for descriptors, signals and processes came in
1.205), and priorities that change how threads are scheduled.

### C++ programs (freemac 1.203, Ferry 0.30.0)

Mac programs written in C++ and Objective-C++ now run. They link a Mac's
libc++ and libc++abi, and Ferry serves both from this system's LLVM
libc++ and libc++abi (packages libc++1 and libc++abi1). Ferry opens them
only when a program needs them. Without them, a C++ program stops and
says what to install, and everything else runs as before.

- **The standard library.** Containers, strings, streams (`cout` keeping
  its order with `printf`), string and file streams with their positions,
  locales and `ctype`, regular expressions, `chrono`, `filesystem`,
  `function` and the smart pointers.
- **Exceptions.** They are thrown and caught by this system's libc++abi
  and unwound by its libunwind. They pass through the program, its own
  libraries and this system's code, with typeinfo and `dynamic_cast`
  working across images. `exception_ptr`, nested exceptions and
  `std::terminate`'s handler work too.
- **Threads.** `std::thread`, `mutex`, `condition_variable`, the timed,
  recursive and shared mutexes, `call_once`, futures, promises and `async`
  work on a Mac's layouts.
- **Objective-C++.** Under ARC, C++ ivars are built and destroyed with
  their object, and blocks copy and destroy the C++ objects they capture.
  Objective-C and C++ exceptions cross each other's frames: `@finally`
  and destructors run, `@catch (NSException *)` lets a C++ exception go
  on, and `catch (...)` and `@catch (...)` take either.

`ferry-cc` builds `.cpp` and `.mm` sources with LLVM's libc++ headers
(package libc++-dev) when given `-lc++`. Not yet:

- wide file streams;
- Mac error numbers in error codes from the library (above 34);
- an `operator new` of the program's own used inside the library.

### Thread-local variables (freemac 1.204, Ferry 0.31.0)

Mac programs can now use thread-local variables: C's `__thread` and
`_Thread_local`, Objective-C's `__thread` and C++'s `thread_local`. Each
image's variables are bound to Ferry's own `_tlv_bootstrap`, so every
thread gets its own copy of them the first time it uses one, started from
the image's first values and zeroed where they have none. That holds for
the program, the libraries it links and libraries and plug-ins opened later
with `dlopen`, and for every kind of thread Ferry runs: pthreads,
`NSThread`, `std::thread` and dispatch's worker threads. C++ objects with
constructors are built on each thread when it first uses them, and their
destructors, registered with `_tlv_atexit` or `__cxa_thread_atexit`, run in
reverse order when the thread ends. For the thread that calls `exit`, and
for the main thread when `main` returns, they run before the program's
static destructors. A thread's copies are freed when it ends. `dlsym` of a
thread-local variable gives the calling thread's copy, and the functions in
an image's thread-local init section run once, when the image is set up.
`ferry-cc` links programs that use thread-local variables. The thunk
changes no register but the one it answers in, as the compiler expects,
and it keeps the vector registers too. This was written from the Mach-O
format's public description and the code clang emits, and not compared
with a Mac; `docs/ferry-gui.md` lists what a Mac would settle. The
destructors of threads still running when the program exits are not run,
and the variables of images after the first 128 that have them are reached
the slow way.

### Sockets and streams (freemac 1.205, Ferry 0.32.0)

Mac programs get BSD sockets with Mac layouts. Ferry converts every
socket address between the Mac form (with `sa_len`, and AF_INET6 as 30)
and Linux's, and converts `msghdr` and control messages (32-bit lengths,
4-byte alignment), `timeval` socket options, `addrinfo` (whose
`ai_canonname` comes before `ai_addr` on a Mac), `ifaddrs` (with an AF_LINK
entry for each interface) and `fd_set`. Socket options with Mac numbers are
mapped, and the Mac-only ones are made: SO_NOSIGPIPE (sends are made with
MSG_NOSIGNAL), SO_NREAD, TCP_KEEPALIVE, LOCAL_PEERPID and LOCAL_PEERCRED.
Errors come back as Mac errno and EAI_ values.

kqueue and kevent are built on epoll. Each event in a kqueue gets a
descriptor of its own: a duplicate for READ and WRITE, a timerfd for
TIMER, a pidfd for PROC, an eventfd for USER, and for SIGNAL a counter fed
by Ferry's own signal handler, so the program's disposition stays as it set
it. select and poll take Mac structures and flags. libdispatch's READ,
WRITE, SIGNAL, PROC and TIMER sources run on an internal kqueue served by a
thread.

CFSocket works with a run loop source, using the run loop's descriptor
watching. CFReadStream, CFWriteStream, NSInputStream and NSOutputStream
work over data, files, memory, a bound pair, a native socket, and a host
and port (CFStreamCreatePairWithSocketToHost and
getStreamsToHostWithName:port:inputStream:outputStream:), with delegates,
client callbacks, run loops or a dispatch queue, and blocking use. The
connection is made on a worker thread, so opening never blocks. TLS
(kCFStreamPropertySSLSettings or NSStreamSocketSecurityLevelKey) uses the
system's OpenSSL, and the server's certificates are checked with the same
Security.framework trust calls a program can use itself; the peer trust is
available as kCFStreamPropertySSLPeerTrust. CFNetwork.framework is an alias
of Foundation.

NSNetService and NSNetServiceBrowser are there, but without Bonjour: they
say they will start and then fail with NSNetServicesUnknownError, as a Mac
does when mDNSResponder can't be reached. TXT records are made and read.

### Printing and fonts (freemac 1.206, Ferry 0.33.0)

Mac apps can now print. `NSPrintInfo` holds the paper, margins,
orientation, scaling, pagination and centring in its dictionary, as on a
Mac, and is copied and archived with `NSCoding`; the shared one starts on
the paper this system's locale uses. `NSPrintOperation` prints a view on
pages of that paper, by automatic, fit or clip pagination or by the view's
own `knowsPageRange:` and `rectForPage:`, calling `beginDocument`,
`endDocument`, `beginPageInRect:atPlacement:`, `adjustPageHeightNew:...`,
`drawPageBorderWithSize:` and `pageHeader` and `pageFooter` as Apple's
documentation describes. The pages are drawn by the view's own
`drawRect:` into a PDF with Cairo. The print panel and Page Setup are
GTK's print and page setup dialogs, run modally or as sheets, and what is
chosen in them is written back into the print info; a PDF goes to a file
(Print to File and `NSPrintSaveJob`), to the default PDF viewer (Preview),
or to a printer through GTK or `lp`. `PDFOperationWithView:...` and
`dataWithPDFInsideRect:` make PDF data without a panel, and views and
windows have `print:`, `printJobTitle` and `writePDFInsideRect:toPasteboard:`.
A text view breaks its pages at the edges of lines. `NSDocument`'s Print…
and Page Setup… menu items are enabled and work through
`printOperationWithSettings:error:`, `printDocumentWithSettings:...` and
the document's own print info.

`NSFontManager` lists the installed families and their members from
Pango and fontconfig, makes fonts by family, traits, weight and size, and
converts fonts to and from bold and italic and to other sizes, families,
faces and weights. Its font menu's Bold, Italic, Bigger and Smaller items
work, and the Show Fonts toolbar item opens the font panel. `NSFontPanel`
is GTK's font chooser. What is chosen in it, or in the menu, goes to
`changeFont:` down the responder chain, so a text view changes the
selection's fonts run by run, keeping what wasn't chosen, or the typing
font when nothing is selected.

Left out: accessory views in the panels, the progress panel, printing the
selection, a printer's own margins, multi-page EPS, font collections, the
Styles panel and undo of font changes. This system has no `lp`, so a job
for a printer that the print dialog didn't choose fails here. The work
was written from Apple's documentation and not compared with a Mac;
`docs/ferry-gui.md` lists what a Mac would settle.

### Notifications and the Dock (freemac 1.207, Ferry 0.34.0)

Mac programs can post notifications with UNUserNotificationCenter
(UserNotifications.framework, an alias of Ferry's AppKit) or with the older
NSUserNotificationCenter. Both show them through the desktop's notification
server, over the freedesktop.org `org.freedesktop.Notifications` interface
on the session bus. The notification's title is the summary, and its
subtitle and body make the body, with any markup characters escaped. The
app's name comes from CFBundleDisplayName or CFBundleName, and its icon is
the one Ferry or freemac-mac-app put in the icon theme. Actions become
buttons, a click on the notification itself is the default action, and a
text input action or an NSUserNotification reply button becomes an inline
reply on servers that offer one (KDE's way of doing it). What the user does
comes back on the main run loop and reaches the delegates as on a Mac:
`didReceiveNotificationResponse:` with the action and any text, and
`didActivateNotification:` with the activation type. Removing a delivered
notification closes it on the server. Requests can wait for a time
interval or a calendar date, and NSUserNotifications for a delivery date
with a repeat interval. With no notification server, or no session bus,
nothing is shown, every call still answers, and `FERRY_VERBOSE` says once
why.

The Dock is told about the app with the
`com.canonical.Unity.LauncherEntry` signal, which freemac's Dock reads.
NSApp's dockTile sends a badge label that is a plain number as the Dock's
count, and any other label, such as "New" or "!", as words that freemac's
Dock shows in the badge (`x-freemac-badge-label`, with a count of 1 for
other docks). `requestUserAttention:` makes the app's Dock icon ask for
attention (one bounce, or until the app becomes active for a critical
request), and the delegate's `applicationDockMenu:` is served as a dbusmenu
menu, which freemac's Dock shows in the app's right-click menu, below its
windows. The tile is sent again when freemac's Dock starts.

From freemac 1.208, a badge label that isn't a number, such as "New" or "!",
shows as words in freemac's Dock badge, and the menu from the delegate's
`applicationDockMenu:` shows in the app's right-click menu in freemac's Dock.

### Core Data (freemac 1.209, Ferry 0.35.0)

Mac programs can now use Core Data (`CoreData.framework`). A model is built
in code, or read from the XML source that Xcode keeps in a `.xcdatamodeld`
folder. The model has entities with inheritance, attributes of every
documented type (with default values, and optional, transient and
transformable attributes), and relationships (to-one, to-many and ordered,
with inverses and the nullify, cascade, deny and no-action delete rules).
`NSManagedObject` subclasses get their `@dynamic` accessors made on first
use. The accessors cover objects and scalars, primitive values and the
to-many mutable proxies, and they work with KVC and KVO. Faults, object IDs,
`changedValues` and validation with the documented error codes are there.

`NSManagedObjectContext` inserts, deletes, saves, rolls back, resets and
refreshes, and undoes through its `NSUndoManager`. It posts the will-save,
did-save and objects-did-change notifications. Contexts can be on the main
queue or on a private queue (with `performBlock:` and
`performBlockAndWait:`), and can have a parent context. The merge methods,
`automaticallyMergesChangesFromParent` and the five merge policies work.
`NSFetchRequest` takes a predicate, sort descriptors, a limit and an offset.
It gives objects, object IDs, dictionaries or a count, with or without
unsaved changes. `NSFetchedResultsController` gives sections and tells its
delegate what changed. `NSPersistentContainer` and
`NSPersistentStoreDescription` load stores into Application Support.

The stores are SQLite (this system's SQLite, in Ferry's own table layout),
binary (Ferry's keyed archiver) and in memory. Each keeps its metadata. A
store opens under a changed model when what changed can be inferred:
entities and attributes added or removed. `NSBatchDeleteRequest` and
`NSBatchUpdateRequest` change an SQLite store's rows directly.
`NSArrayController` and `NSObjectController` work in entity mode: they
fetch their content, `add:` inserts and `remove:` deletes. Foundation gained
`NSOrderedSet` and `NSUUID` for Core Data's ordered relationships and UUID
attributes.

Left out: compiled models (`.mom` and `.momd`), whose format isn't
published, so most apps that ship only a compiled model stop there, and
Ferry says so once. Also left out are store files made by a Mac, the XML store, heavyweight migration, and uniqueness constraints. Expressions in fetches came later, in freemac 1.211 (Ferry 0.37.0). The work was written from Apple's documentation and not
compared with a Mac; `docs/ferry-gui.md` lists what a Mac would settle.

### Expressions and decimal numbers (freemac 1.211, Ferry 0.37.0)

Ferry's Foundation now has `NSExpression` and `NSComparisonPredicate` as
public classes, and every predicate the parser reads is built from them.
Expressions come in every documented form: constants, `SELF`, key paths,
variables, functions (also sent to a target), aggregates, the set
expressions, subqueries, `ANYKEY`, blocks and conditionals. The built-in
functions are there, from `sum:`, `count:`, `average:`, `median:`, `mode:`
and `stddev:` to the arithmetic, the bitwise functions, `sqrt:`, `log:`,
`raise:toPower:`, the string functions, `random` and `now`. Format strings
take arithmetic, `FUNCTION`, `TERNARY`, `CAST`, `SUBQUERY` and indexes like
`tags[FIRST]`. `MATCHES` matches regular expressions with this system's ICU,
through `NSRegularExpression`. `predicateWithSubstitutionVariables:` fills
in variables, and predicates can be archived.

`NSDecimalNumber`, `NSDecimalNumberHandler` and the `NSDecimal` functions
(`NSDecimalAdd` and the others, `NSDecimalRound`, `NSDecimalNormalize`,
`NSDecimalCompare`, `NSDecimalString`) do exact arithmetic in base 10, so
0.1 and 0.2 add up to 0.3. Numbers keep up to 38 digits, in the four
rounding modes, and raise the documented exceptions on overflow, underflow
and division by zero unless a handler says not to. Decimal numbers compare
and hash with other `NSNumber`s, and `NSNumber` has `decimalValue`.
`NSScanner` reads them with `scanDecimal:`, `NSNumberFormatter` writes
their digits exactly and makes them with `generatesDecimalNumbers`, and
they go through keyed archiving and `NSJSONSerialization`.

In Core Data, decimal attributes now keep their exact digits, as text, in
the SQLite and binary stores. A store an older Ferry wrote, which kept them
as doubles, is read as before, and an SQLite store's column is changed to
text the first time it is opened for writing. A dictionary fetch takes
`NSExpressionDescription`s in `propertiesToFetch`, with aggregates such as
`sum:`, `count:`, `min:`, `max:` and `average:`, and it groups by
`propertiesToGroupBy` and keeps the groups that pass `havingPredicate`. This
is worked out in memory, and so is `MATCHES` in a fetch's predicate.

Left out: `distanceToLocation:fromLocation:` (Ferry has no Core Location),
archives of predicates made by a Mac, numbers read from JSON as decimals,
aggregates done in SQL, and derived attributes. The work was written from
Apple's documentation and not compared with a Mac; `docs/ferry-gui.md` lists
what a Mac would settle.

### Collection views and rulers (freemac 1.212, Ferry 0.38.0)

Ferry's AppKit now has `NSCollectionView`, in both of its kinds. The
item-based kind takes a data source with sections and items, and makes
`NSCollectionViewItem`s and supplementary views of registered classes or
nibs with `makeItemWithIdentifier:forIndexPath:`, reusing the ones that
scroll out of sight. `NSCollectionViewFlowLayout` lays them out in lines
across or down, with item sizes, spacing, insets, headers and footers
(pinned if asked) and a delegate's own sizes, and
`NSCollectionViewGridLayout` lays them out in rows and columns. Items are
found by point and index path and scrolled to, and selected by code, by
the mouse and by the arrow keys, with the delegate's should and did calls
and single, multiple and empty selection. Items and sections are
inserted, deleted, moved and reloaded, alone or in
`performBatchUpdates:completionHandler:`. The older kind takes a
`content` array and an `itemPrototype`, which is copied for each object,
and binds `content` and `selectionIndexes`. A collection view and its
prototype load from nibs in both forms: the prototype is copied from the
nib, with its own view, outlets, actions and bindings.

`NSRulerView` and `NSRulerMarker` are there too. A scroll view makes its
rulers of the class `rulerViewClass` names when `hasHorizontalRuler` or
`hasVerticalRuler` is set, and lays them out beside the content while
`rulersVisible` is set. Rulers have their thicknesses, a client view,
measurement units (the four built in and any registered by the app), an
origin offset, an accessory view and a ruler line, and they draw their
marks and labels in `drawHashMarksAndLabelsInRect:`, which an app's own
subclass can override, as Sequel Pro's line-number ruler does. Markers
are added, drawn, dragged and dragged off with the client's say, and
added with `trackMarker:withMouseEvent:`.

Left out: animation, dragging items, drawn decoration views, the
compositional layout and diffable data sources, and reading rulers' and
the layouts' settings from nibs. The nib keys of the collection view are
a guess, and the work was written from Apple's documentation and not
compared with a Mac; `docs/ferry-gui.md` lists what a Mac would settle.

### Tracking areas, shadows, animations and other programs (freemac 1.213, Ferry 0.39.0)

Views can track the mouse with `NSTrackingArea`: each mouse event a window
gets is checked against the areas of the views shown in it, and the area's
owner hears `mouseEntered:`, `mouseExited:`, `mouseMoved:` and
`cursorUpdate:` as its options ask, live in the key window, in the active
app, while its view is first responder or always. Views get
`updateTrackingAreas` when their geometry changes, and the older tracking
rectangles and cursor rectangles work too. `NSCursor` shows GTK's named
cursors, or a cursor made from an image, with push, pop and hiding.
Spectacle's and MacPass's controls, Gas Mask's lists and Sequel Pro's
views use these.

Ferry's Core Graphics now draws shadows: `CGContextSetShadow` and
`CGContextSetShadowWithColor` put a blurred, offset copy under each shape,
image, gradient and line of text, and under a transparency layer as a
whole. So `NSShadow` and the `NSShadow` text attribute are drawn, which
gives Flycut's, Spectacle's and KeyCastr's labels and controls their
shadows, and Ferry no longer says that shadows aren't supported.

`NSAnimation` runs on the run loop at its frame rate, blocking or not,
with its four curves, progress marks, its delegate and the progress mark
notification. `NSViewAnimation` moves, resizes and fades views and
windows. KeyCastr and Sequel Pro animate this way.

Programs can talk to each other. `NSDistributedNotificationCenter` carries
notifications between Ferry programs on the D-Bus session bus, with their
user info, and works quietly within the program when there is no bus.
`NSRunningApplication` describes this program and finds the other Ferry
programs by bundle identifier or process, and NSWorkspace lists them.
Flycut and Sequel Pro use these to find their other copies.
`NSAppleScript` is there for the apps that run scripts (KeyCastr and
Spectacle). In 1.213 it ran nothing and answered an error; since 1.326 its
scripts run through Ferry's own AppleScript.

Foundation gained `NSMutableCharacterSet` and the rest of `NSCharacterSet`
(the sets made from Unicode's categories, the URL sets, ranges, bitmaps
and the planes past the first), with percent encoding, which MacPass
uses. AppKit gained `NSTextAttachment`, an image or a cell drawn inline in
text, wherever Ferry draws attributed strings, which Gas Mask uses.

Left out: AppleScript itself, the notifications a Mac's system posts,
programs this system runs without Ferry, layer shadows and shadows in PDF
contexts. The work was written from Apple's documentation and not
compared with a Mac; `docs/ferry-gui.md` lists what a Mac would settle.

### WebKit (freemac 1.214, Ferry 0.40.0)

Mac programs can now show web pages with `WebKit.framework`, which Ferry
draws with this system's WebKitGTK (libwebkit2gtk-4.1). The library is
opened only when a program makes its first web view, so programs that
link WebKit and never show a page don't need it, and where it isn't
installed, or there is no display, a web view stays empty, Ferry says so
once, and the program goes on.

`WKWebView` takes a `WKWebViewConfiguration` with its preferences, a
user content controller and a website data store, the default one or one
of its own that keeps nothing. It loads requests for files, HTML strings
and data, goes back, forward and to an item of its back-forward list,
reloads and stops, and its title, URL, progress, loading state and back
and forward state can be observed with key-value observing.
`evaluateJavaScript:completionHandler:` gives the result as Foundation
objects, in the page's world or in a content world of its own, and user
scripts and script message handlers work in both. The navigation
delegate is asked about each navigation and each response and told when
one starts, is committed, finishes or fails, and the UI delegate shows
the page's alerts, confirms and prompts and makes the new windows a page
opens. `takeSnapshotWithConfiguration:completionHandler:` gives an
`NSImage` of the page.

The older `WebView` is there too, with `WebFrame`, `WebDataSource`,
`WebPreferences`, its frame load, policy and UI delegates and its
progress notifications. `stringByEvaluatingJavaScriptFromString:` answers
at once, and `WebScriptObject` reads, sets and calls the page's objects.

The web view is GTK's own, placed over the `NSView` in its window and
clipped to what its superviews show. It follows the view when it moves,
is resized or hidden, takes the keyboard when it becomes the first
responder, and keeps its page when its window is closed or it moves to
another window.

Left out: downloads, the cookie store and scheme handlers. Requests are loaded as GETs. The DOM classes, `WebFrameView` and subframes in the older `WebView` came in freemac 1.217 (Ferry 0.42.0), in the section below. The work was written from Apple's documentation and
WebKitGTK's, tried on X11 and not on Wayland, and not compared with a
Mac; `docs/ferry-gui.md` lists what a Mac would settle.

### Global hotkeys and other apps' windows (freemac 1.215, Ferry 0.41.0)

Mac apps' global shortcuts now work on freemac's desktop. Carbon's
`RegisterEventHotKey` asks Strata, freemac's Wayfire plugin, to bind the
combination; when the user presses it anywhere, Strata sends the press to
that app alone, and it reaches the app's Carbon event handlers
(`InstallEventHandler`, `GetEventParameter` with the hot-key ID,
`CallNextEventHandler`) and its global key-down monitors. Only the
combinations an app registered ever reach it, and each needs Command,
Option or Control (or is a function key), so no app can read other keys
this way. Spectacle's and ShiftIt's window shortcuts and Flycut's
clipboard key use this. On another desktop, a hotkey is still accepted
but never pressed.

Window managers can move and resize other apps' windows, as on a Mac,
through enough of the Accessibility API: the system-wide and application
elements, the focused app and its focused window, every window's title,
position, size and minimized and full-screen state, and `AXRaise`, with
`AXValue` for points and sizes. Each move goes to Wayfire as a
configure-view call, onto another display when the window is moved there.
`NSScreen` lists every display, with its visible frame, from Wayfire.

As on a Mac, the user decides. Until an app is allowed, every call answers
that the API is disabled. The first time the app asks with the prompt
option, freemac asks "Allow “Spectacle” to control other windows?", keeps
the answer, and never asks again; Dials > Privacy & Security > Control
Other Windows can turn an app off or forget it.

Left out: what is inside other apps' windows (their buttons and text),
observers, reading other apps' key presses in general (KeyCastr), and
plain keys as hotkeys. None of the apps was run again. The work was written
from Apple's documentation and not compared with a Mac; `docs/ferry-gui.md`
lists what a Mac would settle.

### WebKit's frames and DOM (freemac 1.217, Ferry 0.42.0)

The older `WebView` now has its frame views and the DOM classes, which
Markdown editors like MacDown use to keep the preview where the text is.
Each frame has a `WebFrameView` whose document view is as large as the
page and sits in a scroll view scrolled where the page is: a program can
read the page's height, watch the clip view's bounds as the page scrolls,
and scroll the page with `scrollPoint:` or `scrollToPoint:`.

`DOMDocument`, `DOMElement`, `DOMHTMLElement` and some thirty of its
subclasses, `DOMText`, `DOMAttr`, `DOMNodeList`, `DOMHTMLCollection` and
`DOMCSSStyleDeclaration` read and change the page as a Mac's do: finding
nodes by id, tag, class and selector, making and moving them, their
attributes, HTML, text, style, sizes and scroll positions. Each call
waits for the page, as `stringByEvaluatingJavaScriptFromString:` does,
one object stands for each node while it is kept, and an exception in
the page raises `DOMException`.

The older `WebView` also knows its subframes now: `childFrames`, their
names and documents, and their loads told to the frame load and policy
delegates for the right frame. The resource load delegate is told of
each resource a page loads, the preferences' user style sheet is
applied, and `window.open` asks the policy delegate first and gives the
page the new window.

Left out: events, ranges and the other DOM classes, the cookie store,
downloads, and requests' methods, headers and bodies. A subframe's
failed loads aren't told. The work was written from Apple's
documentation, WebKitGTK's and the DOM standards, and not compared with
a Mac; `docs/ferry-gui.md` lists what a Mac would settle.

### What the apps call next (freemac 1.219, Ferry 0.43.0)

A search of the nine apps' public source for the calls Ferry didn't have
came up with these, and this round adds them.

The public source of the nine apps (MacPass, MacDown, Sequel Pro, Gas Mask,
Flycut, ShiftIt, Spectacle, Hex Fiend, KeyCastr) was searched for the calls
they make that Ferry didn't have. Counted by app:

| Calls | Apps |
| --- | --- |
| `addChildWindow:ordered:` (4), `removeChildWindow:` (3), `setCollectionBehavior:` (3), `ignoresMouseEvents`, `hidesOnDeactivate` | Flycut, KeyCastr, Hex Fiend, Sequel Pro, Spectacle, ShiftIt |
| Login items: `LSSharedFileList` and `SMLoginItemSetEnabled` | Gas Mask, ShiftIt, Spectacle, Flycut |
| `checkResourceIsReachableAndReturnError:`, `enumeratorAtPath:`/`NSDirectoryEnumerator`, `displayNameAtPath:` (3 each) | Gas Mask, MacDown, Sequel Pro, MacPass |
| `enumerateSubstringsInRange:options:usingBlock:`, `lineRangeForRange:` (3 each) | MacDown, Sequel Pro, Flycut |
| `NSAffineTransform` (3) | ShiftIt, Hex Fiend, MacDown |
| `NSAssertionHandler`, `NSAssert` and the garbage-collection calls (3) | Sequel Pro, Hex Fiend, KeyCastr |
| String encodings past UTF-8 and Latin-1 | Hex Fiend, Sequel Pro, Flycut |
| `CFArrayRemoveAllValues`, `CFArrayReplaceValues`, `kCFBundleVersionKey` (3), and the Core Foundation string calls RegexKitLite makes | Sequel Pro, MacDown, Hex Fiend |
| `NSFileCoordinator` (2) | MacPass, MacDown |
| `setDropItem:dropChildIndex:`, `setDraggingSourceOperationMask:forLocal:` (3) | not done this round |
| `NSArchiver`/`NSUnarchiver` (3) | not done: the old typed-stream format isn't publicly documented |
| `CGWindowListCopyWindowInfo` (3), posting `CGEvent`s (2) | not done this round |

The WebKit items suggested for this round (downloads, the cookie store,
request bodies, DOM events) are used by none of the nine apps, so they
ranked last and weren't done.

Strings now convert to and from some seventy-five encodings: Ferry's own
for ASCII, Latin-1, the UTF forms and the non-lossy ASCII escapes, and
ICU's for the rest (Mac Roman, the Windows code pages, Shift JIS, EUC,
GB 18030, Big5, KOI8 and their kin), with their names, IANA names and
Windows code pages on Core Foundation's side, and a file's encoding found
from its bytes. Hex Fiend, Sequel Pro and Flycut need these. Text can be
walked by line, paragraph, word, sentence and composed character
(`enumerateSubstringsInRange:options:usingBlock:`, `lineRangeForRange:`),
normalized in the four Unicode forms, and searched for characters from a
set in any direction, as MacDown, Sequel Pro and Flycut do.

Core Foundation's arrays and dictionaries take callbacks of their own, as
Sequel Pro and Hex Fiend use them from C for plain pointers and C strings,
with the rest of their calls (binary search, sorting, replacing ranges,
applying functions), `CFUUID`, more of `CFURL` and `CFString`, and the
bundle keys.

The file calls Gas Mask, MacDown, Sequel Pro and MacPass make are in:
directory enumerators, display names, setting attributes, links, URL
resource values and reachability, the trash (freedesktop.org's, so the
desktop's own trash shows what an app throws away), bundle resources by
URL, and `NSFileCoordinator` with file presenters within one program.
`NSAssert` and its kin raise as on a Mac, and the garbage-collection calls
of older apps do nothing harmful.

Windows can have child windows that move, hide and close with their
parent, panels hide while their app isn't active, and the window
properties menu-bar apps set (ignoring the mouse, collection behaviour,
levels) are kept. `NSAffineTransform` transforms points, paths and
drawing, and paths give their elements back.

Login items, which Gas Mask, ShiftIt, Spectacle and Flycut offer, are
freemac's own: an app the user asks to open at login gets an entry in
`~/.config/autostart` that runs it through Ferry, and it shows in Dials >
Login Items, where it can be taken off. `SMLoginItemSetEnabled` does the
same for a helper inside the app, without listing it.

Left out: table views' drop retargeting, `NSArchiver`, listing other
programs' windows and posting events, and the WebKit items (downloads, the
cookie store, request bodies and DOM events), which none of the nine apps
uses. None of the apps was run again; `docs/ferry-gui.md` lists what a Mac
would settle.

### Other apps' windows, posted keys, drag and drop (freemac 1.220, Ferry 0.44.0)

What 1.219's search of the nine apps' source found and left for later.

| Calls | Apps | Now |
| --- | --- | --- |
| `CGWindowListCopyWindowInfo`, `kCGWindowNumber`, `kCGWindowOwnerPID`, `kCGWindowBounds`, `kCGWindowLayer` | ShiftIt, MacPass | done, behind Control Other Windows for other apps' windows |
| `CGEventCreateKeyboardEvent`, `CGEventSetFlags`, `CGEventPost` (Flycut's Cmd-V to paste, MacPass's Autotype) | Flycut, MacPass | keys done, behind the same consent; mouse posting and event taps refused |
| `setDropRow:dropOperation:`, `setDraggingSourceOperationMask:forLocal:`, `tableView:writeRowsWithIndexes:toPasteboard:`, `tableView:validateDrop:…`, `tableView:acceptDrop:…` | Sequel Pro, MacPass | done, within the app |
| `setDropItem:dropChildIndex:`, `outlineView:writeItems:toPasteboard:`, `outlineView:pasteboardWriterForItem:`, `outlineView:validateDrop:proposedItem:proposedChildIndex:` | MacPass, Sequel Pro, Gas Mask | done, within the app |
| `CFSetCreateMutable`, `CFBag…` with callbacks | asked for this round; none of the nine apps' source calls them directly | done |
| `NSFilePresenter`, `presentedItemDidChange` | Hex Fiend, MacPass | `NSDocument` presents its file, for writers in the same program |

**Consent.** Listing other apps' windows and pressing keys in them use the
answer the user already gave in freemac's question "Allow “App” to control
other windows?" (freemac 1.215): `AXIsProcessTrusted` reads
`~/.config/freemac/window-control.json` on every call, so turning an app off
in Dials takes effect at once. Without that answer:

- `CGWindowListCopyWindowInfo` lists only the app's own windows (an app
  may always list its own, as on a Mac);
- `CGEventPost` drops the keys with a warning naming Dials > Privacy &
  Security > Control Other Windows;
- `CGEventPostToPid` to the app's own process still works (it goes
  straight into the app's event queue, never to the compositor);
- `CGPreflightPostEventAccess` answers NO and `CGRequestPostEventAccess`
  asks freemac's same question.

`CGPreflightListenEventAccess`, `CGRequestListenEventAccess` and
`CGPreflightScreenCaptureAccess` always answer NO: Ferry has no way to
watch other apps' input or their pixels, so it doesn't pretend to.

**Windows.** Other apps' windows are Wayfire's toplevel views (from
`window-rules/list-views`, the same IPC socket `AWayfire.m` uses for
Accessibility), newest-focused first, with Strata's `view-pids` for the
owner's process, the app id's last part for its name, and frames in the
Mac's top-left screen space. Window numbers for them are
`0x40000000 | view id`, so they never collide with the app's own.
`kCGWindowListOptionOnScreenOnly`, `…OnScreenAboveWindow`,
`…OnScreenBelowWindow` and `…IncludingWindow` are honoured.
`CGWindowListCreateImage` makes a picture only of one of the app's own
windows (from its views' drawing) and gives NULL for anything else.

**Keys.** Strata's `press-key` presses and releases keys
through the compositor's own seat, as if typed, into whichever window has
the focus. `CGEventPost` turns a Mac virtual key code into a Linux key code,
presses the flags' modifiers (Command as the Super key, Control, Option as
Alt, Shift), taps the key and lets the modifiers go, always, even when a
press fails. A key-down posts the key; the key-up that follows it is
already done. `CGEventKeyboardSetUnicodeString` text is typed key by key
only while the keyboard layout is US English (`strata/input-source`), since
with another layout the same keys type other characters; otherwise it is
dropped with a warning. `CGEventPostToPid` for another app's process posts
only when that process owns the focused view. Mouse and scroll events have
no safe route (Strata's pointer IPC only reads), so they are dropped with a
warning, and `CGEventTapCreate` gives NULL with a warning: nothing on
freemac lets an app watch other apps' input.

**Drag and drop.** A drag within the app is a session of Ferry's own: the
dragging source's operation mask (Option for Copy, Control for Link,
Command for Generic, unless the source ignores the modifiers), the
destination under the pointer in any of the app's windows told
`draggingEntered:`, `draggingUpdated:`, `draggingExited:`,
`prepareForDragOperation:`, `performDragOperation:` and
`concludeDragOperation:`, and the source `draggingSession:endedAtPoint:operation:`.
Tables start one when a selected row is dragged 4 points (vertically, by
default) and the data source writes it (`tableView:pasteboardWriterForRow:`
or `tableView:writeRowsWithIndexes:toPasteboard:`); a click on one of
several selected rows waits for the mouse to come up, so the selection can
be dragged. A drop is proposed above a row from its top quarter, below it
from its bottom quarter and on it from the middle (past the last row, at
the end), and the data source may change it with `setDropRow:dropOperation:`
in `tableView:validateDrop:proposedRow:proposedDropOperation:`. Outlines
propose an item and child index the same way and
`setDropItem:dropChildIndex:` retargets them; a drop between the children of
a closed item shows on the item. The drop is drawn as a ring around the row
or a line between rows, in the accent colour, indented to the level in an
outline.

**Sets and bags.** `CFSet` with `kCFTypeSetCallBacks` is an `NSSet`; with
other callbacks, or none, it is a hash table of Ferry's own that calls them
to keep, compare, hash, describe and free values, and still answers
Foundation's set methods. `CFBag` counts its values.

**Documents.** A document the document controller holds is a file
presenter: a coordinated write to its file reads the file again when the
document has no unsaved changes and its modification date moved, and a
move it is told of sets its `fileURL`. Changes made by other programs
aren't seen, since Ferry's `NSFileCoordinator` works within one program.

Left out: dragging between apps (Wayland's drag and drop would need the
pasteboard's types offered across), drag images (rows aren't drawn under
the pointer), promised files, posting mouse events, event taps, pictures
of other apps' windows, and typing with a layout other than US English.

### Building the nine apps again (freemac 1.221, Ferry 0.45.0)

Every `.m` file in the nine apps' own targets, compiled with `ferry-cc
-fsyntax-only` against Ferry's SDK (the apps' prefix headers and include
paths as their projects set them):

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 24 | 11 | 19 |
| ShiftIt | 23 | 4 | 14 |
| Spectacle | 31 | 18 | 23 |
| Gas Mask | 43 | 23 | 36 |
| MacPass | 156 | 53 | 63 |
| MacDown | 35 | 12 | 23 |
| Sequel Pro | 204 | 0 | 142 |
| KeyCastr | 17 | 7 | 12 |
| Hex Fiend | 104 | 11 | 86 |
| All nine | 637 | 139 | 418 |

What was missing, by how many apps needed it:

| Calls | Apps | Now |
| --- | --- | --- |
| `TargetConditionals.h`, `Availability.h`, `AvailabilityMacros.h`, `sys/cdefs.h`, `PATH_MAX`, `MAXPATHLEN`, `u_int32_t` and the other BSD types | all nine | done |
| `NSUnarchiver`, `NSArchiver`, `encodeValueOfObjCType:at:`, `decodeObject` | Hex Fiend, KeyCastr, Sequel Pro | done; a Mac's typedstream archives give nil with a note |
| `Quartz/Quartz.h` (`QLPreviewPanel`, `PDFView`) | MacPass, KeyCastr, Sequel Pro | not done |
| `NSEventTrackingRunLoopMode`, `NSModalPanelRunLoopMode` | Flycut, Hex Fiend, Sequel Pro | done; Ferry's run loop runs every source in every mode |
| `NSKeyValueChangeKey`, `NSMappedRead`, `NSAtomicWrite`, `NSRegistrationDomain` and other older or newer names | Hex Fiend, KeyCastr, Sequel Pro, MacDown | done |
| `initWithArray:copyItems:`, `NSSwapBigIntToHost`, `JSONObjectWithStream:options:error:` | Hex Fiend, Sequel Pro, MacDown | done |
| `NSTextStorageDelegate`, `editedMask`, `editedRange` | Gas Mask, Sequel Pro | done |
| `boundingRectForGlyphRange:inTextContainer:` | MacDown, Sequel Pro | done, one glyph for each character |
| `NSScriptCommand` (in a header 19 of Sequel Pro's files include) | Sequel Pro | done; Ferry receives no Apple events, so it never makes one |
| `CGFunctionCallbacks`, `CGShadingCreateAxial`, `CGContextDrawShading` (its tab bar) | Sequel Pro | done |
| `TRUE`, `FALSE`, `boolean_t`, `NSSortStable`, `userCanceledErr`, `NSMenuDidEndTrackingNotification`, `NSImageNameComputer` | Flycut, Spectacle, Hex Fiend, MacPass, Sequel Pro | done |
| `+windowFrameColor`, `NSSetFocusRingStyle`, `NSFocusRingOnly`, `cancelTracking`, `setHighlightsBy:` | Flycut, Spectacle, Hex Fiend, MacPass, Sequel Pro | done |
| `NSLeftMouseDraggedMask`, `NSSmallControlSize` and the other older names | Flycut, Sequel Pro | done |
| `JavaScriptCore/JavaScriptCore.h` | MacDown, Spectacle | not done |
| `NSLayoutConstraint` | Flycut, MacPass | not done |
| `Sparkle/SPUUpdater.h` | MacPass, Spectacle | the apps' own updater framework, not Ferry's to provide |
| `TISCopyCurrentKeyboardInputSource`, `UCKeyTranslate`, `kVK_ANSI_A` and the other key codes | Flycut, Spectacle, KeyCastr, MacPass | done, English (US) |
| `NSMapTable`, `NSHashTable`, `NSPointerArray` | Hex Fiend, Sequel Pro | done |
| `FSRef`, `FSPathMakeRef`, `FSMoveObjectToTrashSync` | Hex Fiend, Gas Mask | done |
| `endEditingFor:`, `currentEditor`, `beginModalSessionForWindow:` | Sequel Pro | done; a text field is its own field editor |
| `NSAppearance`, `NSAppearanceNameDarkAqua` | Hex Fiend, Sequel Pro | done; Ferry draws in the light appearance only |
| `+colorNamed:` | Gas Mask | answers nil: an app's colours are in its compiled asset catalogue, which Ferry doesn't read |
| The accessibility constants (`NSAccessibilityRoleAttribute`, `NSAccessibilityButtonRole` and the rest), `NSRuleEditor`, `NSMatrix`, `NSColorList`, `NSURLComponents`, `NSTitlebarAccessoryViewController`, `FSEventStream…`, `CFNotificationCenter`, `NSConnection`, `NSPICTImageRep` | one app each | not done |

### Building the nine apps, 1.222 (freemac 1.222, Ferry 0.46.0)

Every `.m` file in the nine apps' own targets was compiled with `ferry-cc
-fsyntax-only` against Ferry's SDK. Each target's prefix header was used, and
KeyCastr's ARC targets were built with `-fobjc-arc`. This survey script
finds 608 files, not the 637 that 1.221 counted, so both columns below come
from the same script, before and after this work.

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 23 | 18 | 20 |
| ShiftIt | 23 | 17 | 18 |
| Spectacle | 31 | 23 | 26 |
| Gas Mask | 43 | 35 | 36 |
| MacPass | 159 | 55 | 58 |
| MacDown | 35 | 12 | 13 |
| Sequel Pro | 172 | 128 | 131 |
| KeyCastr | 17 | 11 | 11 |
| Hex Fiend | 105 | 70 | 70 |
| All nine | 608 | 369 | 383 |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| `@import Foundation;`, `@import AppKit;` and the other modules | KeyCastr, Flycut | done |
| `NSLayoutConstraint`, anchors, `NSDictionaryOfVariableBindings`, the visual format language | Flycut, MacPass | done, with a solver |
| `NSAccessibility` names and protocol methods, `kAX` names | Spectacle, MacPass, Sequel Pro | done; values are kept, since there's no screen reader |
| `NSFontDescriptor`, `NSFontSymbolicTraits` | MacPass, MacDown, Sequel Pro | done |
| `FSEventStreamCreate` and the rest of FSEvents | Hex Fiend, Gas Mask | done, on inotify; no history from before a stream starts |
| `Quartz/Quartz.h`, `QLPreviewPanel`, `QLPreviewView` | MacPass, KeyCastr, Sequel Pro | done; `QCView` loads nothing |
| `NSRuleEditor` | Gas Mask, Sequel Pro | done |
| `JavaScriptCore/JavaScriptCore.h` (the C API, `JSContext`, `JSValue`, `JSExport`) | MacDown, Spectacle | done, on this system's JavaScriptCore |

What still stops each app's files (the first error in each file):

- **Flycut (3)**: the app's own `MJCloudKitUserDefaultsSync`; `IOKit/hidsystem/IOLLEvent.h`; a dictionary read into an `NSUInteger` (an error under the newer compiler).
- **ShiftIt (5)**: `X11/Xlib.h` (its X11 driver); `ScriptingBridge/ScriptingBridge.h`; `GetIconRefFromFileInfo`; `ProcessSerialNumber`; a hotkey macro.
- **Spectacle (5)**: the app's own Sparkle; `LSSharedFileListRef` named as an identifier; `NSPreferencePanesDirectory`; two files that subclass `NSObject` with only `Carbon/Carbon.h` imported.
- **Gas Mask (7)**: its Swift bridging header; kqueue's `NOTE_WRITE` and `O_EVTONLY`; `AuthorizationRef`; `SMAppService`; `kSCNetworkFlagsReachable`; `alloca` without `alloca.h`.
- **MacPass (101)**: KeePassKit (60 files) and HNHUi (16), the app's own frameworks; TransformerKit and Sparkle; `kSecClass`; `windowNumbersWithOptions:`; `NSTitlebarAccessoryViewController`; `LSCopyAllHandlersForURLScheme`; `kUTTypeFileURL`; and a dozen single calls (`getValue:size:`, `popUpMenuPositioningItem:atLocation:inView:`, `openURLs:withApplicationAtURL:options:configuration:error:`, `eventWithEventRef:` and others).
- **MacDown (22)**: the app's own frameworks and libraries (MASPreferences, PAPreferences, HBHandlebars, GBCli, JJPluralForm, hoedown, libyaml); a header named in the wrong case (`MPDOcument.h`); `version.h`, made by its build; `base64Encoding`; `hasMarkedText`; `NSCursorAttributeName`; `addSuiteNamed:`.
- **Sequel Pro (41)**: `NSConnection` (3); `NSTokenFieldCellDelegate` (3); `complex.h` (3); `NSCalendarDate`; `NSPersistentStoreCoordinator` in its own headers; `NSPrintPanelAccessorizing`; `NSTextTab`; `NSAppleEventManager`; `SecTrustedApplicationRef`; `NSPICTImageRep`; `NSColorSpace` and `NSColorList`; `WebHistoryItem`; `bzlib.h`; `CFXMLCreateStringByEscapingEntities`; `getlogin`; `object_getInstanceVariable`; `NSFileTypeForHFSTypeCode`; and a few older names (`unimpErr`, `Nanoseconds`, `NSThickSquareBezelStyle`).
- **KeyCastr (6)**: `CFNotificationCenterRef`; `CFMachPortCreateRunLoopSource`; `setFrameUsingName:force:`; `relativeCurveToPoint:controlPoint1:controlPoint2:`; a `__weak` in a file built without ARC; the app's own ShortcutRecorder.
- **Hex Fiend (35)**: its Swift bridging header and generated `version.h`; headers named in the wrong case or missing from the checkout (`HFFUnctions.h`, `HFTest.h`, `HFBTree.h`, `FortunateSonIPCTypes.h`); `OSMemoryBarrier` and `OSQueueHead`; `DiskArbitration` and `sys/disk.h`; `PAGE_SIZE`; the remaining Mac text encodings (`kCFStringEncodingMacDevanagari`); `initWithUnsignedInteger:`; `UTTypeEqual`; `NSClickGestureRecognizer`; `CGContextShowGlyphsAtPositions`; `NSFrameRectWithWidthUsingOperation`; bridged casts the newer compiler requires; and a file that uses FSEvents having imported only Foundation (on a Mac, Foundation brings in CoreServices).

### Linking and running the apps (freemac 1.223, Ferry 0.47.0)

The nine apps were cloned again from their public repositories, and every
`.m` file in their own targets was compiled with `ferry-cc -fsyntax-only`
against Ferry's SDK. Each target's prefix header was used, with
`-fobjc-arc` where the target uses ARC and the strict `objc_msgSend`
prototypes where it asks for them. The newer clones have 627 files, so both
columns come from the same script, before and after this work.

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 23 | 20 | 23 |
| ShiftIt | 23 | 18 | 21 |
| Spectacle | 31 | 26 | 31 |
| Gas Mask | 43 | 35 | 38 |
| MacPass | 159 | 58 | 64 |
| MacDown | 36 | 13 | 14 |
| Sequel Pro | 190 | 145 | 148 |
| KeyCastr | 17 | 8 | 8 |
| Hex Fiend | 105 | 72 | 81 |
| All nine | 627 | 395 | 428 |

ShiftIt's two left are its X11 driver, which its NoX11 target leaves out.

Three apps were linked into bundles with their own Info.plist, resources
and frameworks (Sparkle built from its source, ShiftIt's ShortcutRecorder),
and their xibs compiled with `ferry-ibtool`. Started with no display but
the session bus, each is still running ten seconds later. What each does:

| App | When started |
| --- | --- |
| Flycut | Shows its first-launch alert, then its status item, with its icon, and its menu: Search…, the Edit submenu, Clear All, Merge All, Preferences…, About Flycut and Quit, with the clippings above them once there are some. Its shortcut is kept but never pressed |
| Spectacle | Without the accessibility say, opens its own window asking for it, from its nib. With it, shows its status item and menu (About, Check for Updates…, Disable for an hour or for the frontmost app, Preferences…, the window positions and sizes, Undo, Redo and Quit) and opens its preferences window with its shortcut recorders. The status item has no picture, since the asset catalogue isn't compiled. Its shortcuts are kept but never pressed |
| ShiftIt | Without the accessibility say, asks for it in an alert and asks again with each Recheck, as on a Mac. With it, shows its status item with its icon, its menu of window positions and sizes, and a preferences window with its five tabs. Its `NSMatrix` is made as a plain view, and its shortcuts are kept but never pressed |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| Apple events, Launch Services, the Process Manager, `FSGetCatalogInfo` | Flycut | done; events reach the app's own handlers, and no other app's |
| CloudKit, `SecTask` | Flycut | done, with no iCloud account |
| `CFLocale`, `CFDate`, `CFDateFormatter`, `CFError` | Flycut, Sparkle | done |
| `ScriptingBridge/ScriptingBridge.h` | ShiftIt | done; finds no scriptable app, and each event fails with `errAEEventNotHandled` |
| `GetIconRefFromFileInfo`, `AcquireIconRef`, `ReleaseIconRef` | ShiftIt | done |
| `objc_msgSend` with its arguments (the old dispatch prototypes) | ShiftIt | done, as on a Mac unless the target asks for the strict ones |
| `NSTouchBar` and its items | Sparkle | done; never shown |
| `fts`, `statfs`, `asl`, `os_log`, `O_SYMLINK`, `fchown` | Sparkle | done |
| `UTType...` and `kUTType...` | Sparkle, Hex Fiend, MacPass | done, from Apple's published list of types and the app's own declarations |
| `NSURLDownload` | Sparkle | done; downloads can't be resumed |
| `SecItemImport`, `SecVerifyTransformCreate`, the digest and read transforms | Sparkle | done; signing isn't |
| `AuthorizationCreate` and the rest | Sparkle, Gas Mask | done; never grants a right |
| `IOPMAssertionCreateWithName`, `IOServiceGetMatchingService` | Sparkle | done; assertions are kept but not passed on, and the registry is empty |
| `performFileOperation:source:destination:files:tag:`, `recycleURLs:`, `duplicateURLs:` | Sparkle | done |
| kqueue's `EVFILT_VNODE`, `O_EVTONLY` | Gas Mask | done, on inotify |
| `NSCountedSet`, `uuid_t`, `increaseLengthBy:`, `initWithLong:` and the others | KeePassKit | done |
| `strings.h` | hoedown | done |

What still stops each app's files (the first error in each file):

- **Flycut (0)**: all compile, and it links and runs.
- **ShiftIt (2)**: `X11/Xlib.h`, its X11 driver, left out of the NoX11 target that was linked.
- **Spectacle (0)**: all compile, and it links and runs.
- **Gas Mask (5)**: its Swift bridging header; `SMAppService`; `kSCNetworkFlagsReachable`; `alloca` without `alloca.h`; its launcher, which uses `NSString` having imported nothing. Its MainMenu.xib is in the older archive format, which `ferry-ibtool` doesn't read.
- **MacPass (95)**: KeePassKit (60 files) and HNHUi (16); TransformerKit and Sparkle; `CIImage`; `windowNumbersWithOptions:`; `kSecAttrApplicationTag`; `NSTitlebarAccessoryViewController`; and single calls (`getValue:size:`, `popUpMenuPositioningItem:atLocation:inView:`, `openURLs:withApplicationAtURL:options:configuration:error:`, `eventWithEventRef:`, `mutableString`, a `CGSize` in a boxed expression).
- **MacDown (22)**: its libraries (MASPreferences, PAPreferences, HBHandlebars, GBCli, JJPluralForm, hoedown, libyaml), whose headers come from its Pods; a header named in the wrong case (`MPDOcument.h`); `version.h`, made by its build; `addSuiteNamed:`; `hasMarkedText`; `NSCursorAttributeName`.
- **Sequel Pro (42)**: `NSConnection` (3); `NSTokenFieldCellDelegate` (3); `complex.h` (3); `alloca` without `alloca.h` (3); `NSCalendarDate`; `NSPersistentStoreCoordinator` in its own headers; `SecTrustedApplicationRef`; `NSPrintPanelAccessorizing`; `NSTextTab`; `NSAppleEventManager`; `NSPICTImageRep`; `NSColorSpace` and `NSColorList`; `WebHistoryItem`; `NSToolTipTag`; `bzlib.h`; `CFXMLCreateStringByEscapingEntities`; `getlogin`; `object_getInstanceVariable`; `NSFileTypeForHFSTypeCode`; and older names (`unimpErr`, `Nanoseconds`, `NSThickSquareBezelStyle`, `NSExcludedElementsDocumentAttribute`).
- **KeyCastr (9)**: `CFNotificationCenterRef`; `CFMachPortCreateRunLoopSource`; `setFrameUsingName:force:`; `relativeCurveToPoint:controlPoint1:controlPoint2:`; a `__weak` in a file built without ARC; files that use `NSColor` and `NSEventType` having imported only Foundation; its ShortcutRecorder's headers.
- **Hex Fiend (24)**: its Swift bridging header (2); `OSMemoryBarrier` and `OSQueueHead`; `DiskArbitration` and `sys/disk.h`; `mach/message.h`; `PAGE_SIZE`; the remaining Mac text encodings (`kCFStringEncodingMacDevanagari`); `NSClickGestureRecognizer`; `CGContextShowGlyphsAtPositions`; `NSFrameRectWithWidthUsingOperation`; `setRefusesFirstResponder:`, `orderedDocuments`, `ancestorSharedWithView:`, `enclosingMenuItem`, `makeObjectsPerformSelector:` on a set; `uint64` in its templates; a header named in the wrong case (`HFFUnctions.h`).

The apps' own frameworks, compiled the same way from their public source:

| Framework | App | Files | Compile now | What stops the rest |
| --- | --- | --- | --- | --- |
| KeePassKit | MacPass | 96 | 68 | its own headers as its build lays them out (15); KissXML (6); Argon2's header (3); `NSColorSpace`; `NSURLComponents`; `CC_MD2_DIGEST_LENGTH`; `CGImageDestinationRef` |
| KissXML | MacPass | 5 | 2 | `libxml/tree.h`: libxml2, which Ferry's SDK doesn't have |
| TransformerKit | MacPass | 7 | 0 | `@import Darwin;` |
| HNHUi | MacPass | 19 | 14 | `NSColorSpace`; `fontAttributesInRange:`; a window's `animations`; `truncatesLastVisibleLine`; `validateMenuItem:` on `NSSecureTextView` |
| handlebars-objc | MacDown | 38 | 37 | subscripting an `id<NSFastEnumeration>` |
| hoedown, libyaml, GBCli | MacDown | 9, 8, 6 | all | nothing |
| MASPreferences | MacDown | 1 | 0 | `commitEditing` on a view controller |
| M13OrderedDictionary | MacDown | 1 | 0 | a generic type it declares |

None of them was linked yet, and Sequel Pro's MySQL framework wasn't
reached: it needs the MySQL client library built for Ferry.

### Shortcuts, asset catalogues and KeyCastr (freemac 1.224, Ferry 0.48.0)

The same 627 files as in 1.223 were compiled again with `ferry-cc
-fsyntax-only`, before and after this work, by one survey script. The
script now finds a header that a source names in another case
(`SUlog.h`, `MPDOcument.h`, `<HexFiend/HFFUnctions.h>`), as a Mac's disk
does. That is why the "before" column is a little higher than 1.223's
"now".

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 23 | 23 | 23 |
| ShiftIt | 23 | 21 | 21 |
| Spectacle | 31 | 31 | 31 |
| Gas Mask | 43 | 39 | 39 |
| MacPass | 159 | 64 | 64 |
| MacDown | 36 | 16 | 20 |
| Sequel Pro | 190 | 148 | 149 |
| KeyCastr | 17 | 12 | 17 |
| Hex Fiend | 105 | 81 | 81 |
| All nine | 627 | 435 | 445 |

With hoedown, LibYAML and GBCli built as frameworks, 21 of MacDown's files
compile.

Global shortcuts were pressed through the stand-in for Wayfire's IPC
that the tests use, with the app started with no display. Every
combination an app registered with Strata was pressed once:

| App | When its shortcuts are pressed |
| --- | --- |
| Spectacle | Registers its 18 shortcuts. Each press resizes or moves the focused window: centre, full screen, the halves, the corners, the next and previous thirds, larger and smaller. Its status item shows its picture from the asset catalogue |
| Flycut | Registers its shortcut. A press runs its handler, which opens the bezel on the main screen (not drawn with no display) |
| KeyCastr | Registers none until the user records one; shows its status item with its icon |

KeyCastr was linked into a bundle as the other three were:

- ShortcutRecorder and Sparkle 2 (with its ed25519 code) were built from
  their source as frameworks.
- KCVisualizer was built as a framework, and the Default, Minimal and
  Svelte visualizers as plug-ins.
- Its xibs were compiled with `ferry-ibtool`.

Under X it shows Sparkle's "Check for updates automatically?" window and
its status item. Its About window's Quartz Composer animation doesn't
run, and it shows no keystrokes. Its event tap is `NULL`, since Wayland
lets no app read another app's keys, and KeyCastr says nothing about
that. On freemac's desktop it puts its status item in the menu bar.
Sparkle 2's XPC services never connect: every call to them fails, as on
a Mac without the services.

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| `RegisterEventHotKey` presses on the dispatcher target, `LSUIElement` and `LSBackgroundOnly`, `frontmostApplication` from Wayfire's focused window, `TransformProcessType`, a control class's own cell | Spectacle, Flycut, KeyCastr | done |
| `ferry-actool`; `imageNamed:`, `colorNamed:`, `NSDataAsset`, the app icon from an `.icns` file's largest PNG | Spectacle, KeyCastr's ShortcutRecorder | done; `Assets.car` isn't read, image stacks and symbol sets aren't compiled |
| `CFNotificationCenter` (local, distributed, Darwin), `CFMachPort` | KeyCastr | done; there are no Mach ports, so `CFMachPortCreate` gives `NULL` |
| `os_trace`, `os_activity`, `audit_token_t`, the PowerPC CPU subtypes | Sparkle 2, ShortcutRecorder | done |
| `NSXPCConnection`, `NSXPCInterface`, `NSXPCListener` | Sparkle 2 | done; a connection never connects, and its proxies fail with `NSXPCConnectionInvalid` |
| `SMJobBless`, `SMJobSubmit`, `SMJobRemove`, `SMJobCopyDictionary`, `AuthorizationRightGet` and `Set` | Sparkle 2 | done; there's no launchd, so each is refused |
| bookmarks and security scopes, `NSURLVolumeIdentifierKey`, a bundle's other folders, auxiliary executables, `bundleWithIdentifier:` for loaded frameworks, `allFrameworks`, `allBundles` | Sparkle 2, ShortcutRecorder | done; a bookmark holds the path only |
| `renamex_np`, `renameatx_np`, `renameat`, `O_NOFOLLOW_ANY`, `utimes`, `futimes`, `lutimes` | Sparkle 2 | done, on `renameat2`, `openat2` and the Mac's `struct timeval` |
| `rangeOfData:` backwards and anchored, plists from URLs, `writeToURL:atomically:`, localized case changes, `NSHomeDirectoryForUser`, `addSuiteNamed:` | Sparkle 2, MacDown | done |
| JSON with a comma before `]` or `}` | ShortcutRecorder | done |
| Markdown in attributed strings, `NSPresentationIntent` | Sparkle 2 | the intents are there; Markdown isn't read and the initializers fail |
| `WKContentRuleListStore` | Sparkle 2 | done; nothing is compiled, so nothing is blocked |
| window frames by name, tool-tip rects, `relativeCurveToPoint:`, layout direction, control tint, `NSTextTab` and tab stops, `colorWithCatalogName:colorName:`, `parentItem`, `NSStringDrawingContext`, `NSDrawThreePartImage`, `NSDrawNinePartImage`, the function keys up to F35 | KeyCastr, ShortcutRecorder, Sequel Pro | done; nine-part middles are stretched, not tiled |
| `hasMarkedText`, `NSCursorAttributeName`, the text view's `is...Enabled` names | MacDown | done; there's no input method, so there's never marked text |
| the current input source as one object | ShortcutRecorder | done |
| `<qcView>` in `ferry-ibtool` | KeyCastr | done; made as a `QCView`, which can't run a composition |

What still stops each app's files (the first error in each file):

- **Flycut (0)**, **Spectacle (0)**, **KeyCastr (0)**: all compile, and
  they link and run.
- **ShiftIt (2)**: `X11/Xlib.h`, its X11 driver, left out of the NoX11
  target that was linked.
- **Gas Mask (4)**: its Swift bridging header; `SMAppService`;
  `kSCNetworkFlagsReachable`; `alloca` without `alloca.h`.
- **MacPass (95)**: KeePassKit (60 files) and HNHUi (16), plus
  TransformerKit and Sparkle. Then:
  - `windowNumbersWithOptions:` and `kSecAttrApplicationTag`;
  - `NSTitlebarAccessoryViewController`;
  - single calls: `getValue:size:`,
    `popUpMenuPositioningItem:atLocation:inView:`,
    `openURLs:withApplicationAtURL:options:configuration:error:`,
    `eventWithEventRef:`, `mutableString`, `menuForEvent:`;
  - a `CGSize` in a boxed expression, and Core Image's `CIImage` (2).
- **MacDown (16)**: its libraries' headers, from its Pods:
  MASPreferences, PAPreferences, JJPluralForm, M13OrderedDictionary,
  handlebars-objc, and `yaml.h` named bare. Then `version.h`, made by its
  build.
- **Sequel Pro (41)**:
  - `NSConnection`, `NSTokenFieldCellDelegate`,
    `NSPrintPanelAccessorizing`, `complex.h` and `alloca` without
    `alloca.h` (3 each);
  - `NSCalendarDate`, `SecTrustedApplicationRef`, and
    `NSAppleEventManager`;
  - `NSPICTImageRep`, `NSColorSpace`, `NSColorList` and `WebHistoryItem`;
  - `bzlib.h`, `CFXMLCreateStringByEscapingEntities`, `getlogin`,
    `Block_copy`, `object_getInstanceVariable` and
    `NSFileTypeForHFSTypeCode`;
  - older names (`unimpErr`, `Nanoseconds`, `NSThickSquareBezelStyle`,
    `NSTexturedBackgroundWindowMask`,
    `NSExcludedElementsDocumentAttribute`);
  - a few calls that return `id` where a value is wanted.
- **Hex Fiend (24)**:
  - its Swift bridging header (2);
  - `OSMemoryBarrier` and `OSQueueHead`;
  - `DiskArbitration`, `sys/disk.h` and `servers/bootstrap.h`;
  - `PAGE_SIZE`;
  - the remaining Mac text encodings;
  - `NSClickGestureRecognizer`, `CTFontCopyCharacterSet`,
    `CGContextShowGlyphsAtPositions` and
    `NSFrameRectWithWidthUsingOperation`;
  - `setRefusesFirstResponder:`, `orderedDocuments`,
    `ancestorSharedWithView:`, `enclosingMenuItem`, and
    `makeObjectsPerformSelector:` on a set;
  - `uint64` in its templates (3), and a parse error inside its data
    inspector's fetch macros.

MacDown's libraries, built from their public source into frameworks:

| Library | Files | Built | What it does under Ferry |
| --- | --- | --- | --- |
| hoedown | 9 | all | turns Markdown into HTML |
| LibYAML | 8 | all | parses YAML |
| GBCli | 4 | all | reads command-line options into settings |
| handlebars-objc | 38 | 35 | not usable: its lexer is a flex file, and flex wasn't available to build it. One file subscripts an `id<NSFastEnumeration>`, and two need the framework's headers laid out as its build lays them |

### MacPass and MacDown (freemac 1.225, Ferry 0.49.0)

The same 627 files as in 1.224 were compiled again with `ferry-cc
-fsyntax-only`, before and after this work, by the same survey script.
MacPass's dependencies (KeePassKit, KissXML, HNHUi, TransformerKit and
Sparkle) are now checked out in its clone under `Carthage/Checkouts`,
where its build looks for them, and MacDown has the pod headers that
are plain copies (`Pods/Headers`).
Both columns were counted that way, the "before" one with Ferry 0.48.0's
SDK. That is why it is higher than 1.224's "now" (445): MacPass's own
count went from 64 to 114 with its dependencies' headers alone.

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 23 | 23 | 23 |
| ShiftIt | 23 | 21 | 21 |
| Spectacle | 31 | 31 | 31 |
| Gas Mask | 43 | 39 | 39 |
| MacPass | 159 | 114 | 159 |
| MacDown | 36 | 21 | 21 |
| Sequel Pro | 190 | 149 | 150 |
| KeyCastr | 17 | 17 | 17 |
| Hex Fiend | 105 | 81 | 82 |
| All nine | 627 | 496 | 543 |

The survey doesn't build MacDown's libraries. With them built as
frameworks, all 36 of MacDown's files compile and it links, as MacPass
does.

The frameworks, built from their public source:

| App | Framework | Files | What it does under Ferry |
| --- | --- | --- | --- |
| MacPass | KissXML | 5 | reads and writes XML through this system's libxml2 |
| MacPass | TransformerKit | 7 | its value transformers, the cryptographic ones included |
| MacPass | KeePassKit | 96 (8 of them Argon2) | reads KeePass 1 and 2 databases and unlocks them with a password, AES and Argon2 included |
| MacPass | HNHUi | 19 | MacPass's own views and cells |
| MacPass | Sparkle (1.x) | 65 | its updater, as in Flycut |
| MacDown | hoedown, LibYAML, GBCli | 21 | as in 1.224 |
| MacDown | handlebars-objc | 38, its parser and a lexer | renders MacDown's preview templates. Its parser is made with this system's bison; flex isn't on the build machine, so its lexer is a hand-written one in the build script that follows the flex file's rules |
| MacDown | MASPreferences, PAPreferences, JJPluralForm, M13OrderedDictionary | 5 | its preferences window and settings, plural forms and an ordered dictionary |
| MacDown | Sparkle (1.x) | 38 | its updater |

Both apps were run under X with no desktop, given input with XTest:

| App | When run |
| --- | --- |
| MacPass | Opens a KeePass 2 database made for the test with KeePassKit's own writer. Typing the password and pressing Unlock unlocks it. The outline shows the "General" group, selecting it lists "Example login" with its user name, and selecting that fills the inspector with the user name, the password (hidden) and the URL. Its window opens at 700 by 538 points, so the inspector is cut off at the right. It logs that Touch ID can't be used, since `SecKeyCreateRandomKey` fails |
| MacDown | Opens a Markdown file. The editor highlights its syntax, and the preview shows the heading, emphasis, the list, the quote, the code block and the table as HTML. Sparkle asks whether to check for updates. Command-comma opens the preferences window, compiled from MASPreferences's older-format xib, with its toolbar (General, Markdown, Editor, Rendering, Terminal) and the General pane's checkboxes |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| the older xib format in `ferry-ibtool`: objects carried over with their keys, outlets, actions and bindings connected, a window shown unless it isn't visible at launch | MacDown (MASPreferences) | done; Interface Builder's own records (plug-in versions, class descriptions) are left out |
| a class swapper's or custom view's place handed to the object it makes, so references back to it find that object; `windowNibName` overridden by a window controller | MacPass (HNHUi's table, its window controllers) | done |
| `NSGridView`, `NSGridRow`, `NSGridColumn` and `NSGridCell`, from nibs and in code, merged cells included; `<gridView>` in `ferry-ibtool` | MacPass | done |
| an editable text field's intrinsic width (none, as on a Mac) | MacPass's inspector | done |
| Core Image: `CIImage`, `CIFilter` (the affine transform and the QR code generator), `CIContext`, `CIDetector`, `NSCIImageRep` | MacPass (TOTP setup) | done; a QR code comes out empty and detectors find nothing |
| key-value coding through `countOf<Key>` with `objectIn<Key>AtIndex:` or `<key>AtIndexes:`, and through `countOf<Key>`, `enumeratorOf<Key>` and `memberOf<Key>:` | MacPass (KeePassKit's groups and entries) | done |
| `NSURLComponents`, `NSURLQueryItem` | KeePassKit | done, by RFC 3986 |
| `getValue:size:`, a boxed `CGSize`, `mutableString` on a subclass, an empty `NSSet` subclass | MacPass, MacDown | done |
| `NSAppleEventDescriptor`, `NSAppleEventManager` | MacDown | done, over Ferry's Apple Event Manager |
| collections searched with options, among indexes and with sort hints; the dictionary's from-arrays calls | MacDown (M13OrderedDictionary) | done; a concurrent search runs in order |
| `CFStringTransform` and `stringByApplyingTransform:reverse:` (XML hex, fullwidth to halfwidth, combining marks and diacritics removed); full case mapping in `uppercaseString`, `lowercaseString`, `capitalizedString` and `CFStringUppercase` | KissXML, MacPass | done; the transforms that change script return nil |
| `UTType` and its tags, `iconForContentType:`, `CGImageDestination` | MacPass, KeePassKit | done |
| Security transforms' Base64, Base32 and Base32hex encoders and decoders, `kSecLineLength64`, `SecAccessControl`, `kSecAttrApplicationTag` | MacPass, TransformerKit | done; `SecKeyCreateRandomKey` fails with `errSecUnimplemented` |
| MD2 and MD4 in CommonCrypto, `strptime_l` | KeePassKit, TransformerKit | done |
| context menus from `menuForEvent:` and `popUpMenuPositioningItem:`, `NSTitlebarAccessoryViewController`, `windowNumbersWithOptions:`, the window's sharing type, file promises, `NSColorSpace`, the lock image names, `initWithFocusedViewRect:` | MacPass, HNHUi | done; a context menu is Ferry's in-window menu |
| the older web view's selection, `DOMRange`, computed style, the CSS properties by name and a frame's `javaScriptContext` | MacDown | done; what a script gives back is copied as JSON carries it, so functions and nodes don't come back |
| `@import Darwin` and `@import ObjectiveC`, libxml2's headers under `usr/include/libxml2` | KissXML, MacPass | done |

What still stops each app's files (the first error in each file), with
no framework of the apps' own built:

- **Flycut (0)**, **Spectacle (0)**, **KeyCastr (0)**: all compile, and
  they link and run.
- **ShiftIt (2)**: `X11/Xlib.h`, its X11 driver, left out of the NoX11
  target that was linked.
- **Gas Mask (4)**: its Swift bridging header; `SMAppService`;
  `kSCNetworkFlagsReachable`; `alloca` without `alloca.h`.
- **MacPass (0)**: all compile, and it links and runs.
- **MacDown (15)**: only its libraries' headers, since the survey doesn't
  build them: MASPreferences (5), PAPreferences (3), handlebars-objc (2),
  GBCli (2), hoedown, JJPluralForm and M13OrderedDictionary. Built as
  frameworks, they let all 36 compile, and it links and runs.
- **Sequel Pro (40)**:
  - `NSConnection`, `NSTokenFieldCellDelegate`,
    `NSPrintPanelAccessorizing`, `complex.h` and `alloca` without
    `alloca.h` (3 each);
  - `NSCalendarDate` and `SecTrustedApplicationRef` (2 each), and
    `NSScriptExecutionContext`;
  - `NSPICTImageRep`, `NSColorList` and `WebHistoryItem`;
  - `bzlib.h`, `CFXMLCreateStringByEscapingEntities`, `getlogin`,
    `Block_copy`, `object_getInstanceVariable` and
    `NSFileTypeForHFSTypeCode`;
  - older names (`unimpErr`, `Nanoseconds`, `NSThickSquareBezelStyle`,
    `NSTexturedBackgroundWindowMask`,
    `NSExcludedElementsDocumentAttribute`);
  - calls that return `id` where a value is wanted (4), and a method
    declared `void` that returns a value (2).
- **Hex Fiend (23)**:
  - its Swift bridging header (2);
  - `OSMemoryBarrier` (2) and `OSQueueHead`;
  - `DiskArbitration`, `sys/disk.h` and `servers/bootstrap.h`;
  - `PAGE_SIZE`;
  - the remaining Mac text encodings (2);
  - `NSClickGestureRecognizer`, `CTFontCopyCharacterSet`,
    `CGContextShowGlyphsAtPositions` and
    `NSFrameRectWithWidthUsingOperation`;
  - `setRefusesFirstResponder:`, `ancestorSharedWithView:`,
    `enclosingMenuItem`, and `makeObjectsPerformSelector:` on a set;
  - `uint64` in its templates (3), and a parse error inside its data
    inspector's fetch macros.

### Sequel Pro (freemac 1.226, Ferry 0.50.0)

The same 627 files as in 1.225 were compiled again with `ferry-cc
-fsyntax-only`, before and after this work, by the same survey script,
with MacPass's dependencies checked out as in 1.225. The "before" column
is 1.225's "now".

| App | Source files | Compiled before | Compile now |
| --- | --- | --- | --- |
| Flycut | 23 | 23 | 23 |
| ShiftIt | 23 | 21 | 21 |
| Spectacle | 31 | 31 | 31 |
| Gas Mask | 43 | 39 | 40 |
| MacPass | 159 | 159 | 159 |
| MacDown | 36 | 21 | 21 |
| Sequel Pro | 190 | 150 | 188 |
| KeyCastr | 17 | 17 | 17 |
| Hex Fiend | 105 | 82 | 82 |
| All nine | 627 | 543 | 582 |

The two Sequel Pro files left are one file counted in two targets,
`SPAlertSheets.m`, whose method declared `void` returns a value. The
clang of its day warned about that; today's stops. The build, which turns
the warnings off as the survey doesn't, compiles it, and all 158 of the
app target's files with it.

The frameworks:

| Framework | Files | From | What it does under Ferry |
| --- | --- | --- | --- |
| MariaDB Connector/C 3.4 | 36 | its public source, built with `ferry-cc` | the MySQL client protocol, linked into SPMySQL in place of the Mac `libmysqlclient.a` Sequel Pro's repository carries. Built without TLS, with its hashes from CommonCrypto. Three names differ from MySQL 5.5's (the transport `vio`, the SSL mode option and `SERVER_MORE_RESULTS_EXISTS`), and the build forces a header into SPMySQL's files that maps them |
| SPMySQL | 23 | Sequel Pro's source | connects, queries and streams results, over Connector/C |
| QueryKit | 9 | Sequel Pro's source | builds queries |
| PSMTabBar | 13 | Sequel Pro's source | the tab bar. It declares two of the window server's private calls itself, to picture a window while a tab is dragged; the build links do-nothing ones, so the tab drags without its picture |
| Growl, FeedbackReporter, ShortcutRecorder, UniversalDetector | | built, in Sequel Pro's repository | used as shipped. FeedbackReporter names `libgcc_s` and UniversalDetector `libstdc++`, which Ferry doesn't provide; both load without them |
| Sparkle (1.x) | | MacDown's 1.225 build | its updater |

Sequel Pro's `PreferenceDefaults.plist` holds its query editor's colours
and font, and the favourite colours, as data a Mac's `NSArchiver` wrote.
That format is undocumented, and Ferry's `NSUnarchiver` gives nil for it,
so Sequel Pro put nil into an array. The build script writes those values
again with Ferry's own `NSArchiver`, in colours chosen for it (black on
white, with the usual syntax colours), not read from the shipped data.
The built Info.plist's empty `CFBundleVersion` is set to 1, which Sparkle
needs.

Sequel Pro was run under X with no desktop, given input with XTest:

| When | What it does |
| --- | --- |
| First launch, fresh home | Opens its window at 948 by 608 points: the toolbar (database menu, Structure, Content, Relations, Triggers, Table Info, Query, Table History, Users, Console), the favourites list with Quick Connect, and the connection form with its TCP/IP, Socket and SSH tabs, the colour choices, the fields with their placeholders and Connect |
| Second launch | Sparkle's sheet asks whether to check for updates automatically |
| Host 127.0.0.1, user root, port 3306, Connect | "Add to Favorites", "Save changes" and "Test connection" appear under the form. SPMySQL connects through Connector/C to a socket nothing listens on, and the sheet says "Connection failed!" with "MySQL said: Can't connect to server on '127.0.0.1' (36)". The 36 is `EINPROGRESS`, the `errno` left by Connector/C's non-blocking connect, which it reports rather than the socket's own error (61, connection refused, which Ferry gives, as a test program shows). No server is installed, so no query was run |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| `NSColorList`, the HFS type code calls (`NSFileTypeForHFSTypeCode` and the rest), base coordinates (`convertBaseToScreen:` and the others), the layout manager's glyph queries and `backgroundLayoutEnabled` | Sequel Pro | done; a colour list is read from and written to Ferry's own archives |
| `NSMatrix`, with its modes, cells by row and column, `selectedTag` and rows running down from the top | Sequel Pro | done |
| `NSSpellChecker` | Sequel Pro | done; it knows no words, so it finds nothing to correct |
| `NSPICTImageRep` | Sequel Pro | done; it reads no PICT data |
| `NSTokenFieldCellDelegate`, `NSPrintPanelAccessorizing`, `graphicsPort` (the context's `CGContext`) | Sequel Pro | done |
| the rest of `NSCell`: represented object, numeric values set and taken from another control, type, mixed and next state, `sendActionOn:`, first responder, undo, single line mode, focus ring, writing direction, key equivalent and `compare:` | Sequel Pro | done |
| a window's alpha applied to its window on screen, kept off screen at 0 | Sequel Pro (fades its window in) | done |
| a frame set to the one a view already has posts nothing | Sequel Pro | done |
| `NSCalendarDate`: its formats, fields, time zones, arithmetic and parsing | Sequel Pro | done |
| `NSScriptExecutionContext`; `NSConnection` by registered name between the threads of one program, with its root proxy | Sequel Pro's SSH tunnel | done; another program's connection isn't found |
| `CFXMLCreateStringByEscapingEntities` and its unescaping twin, the DriverServices clock, `unimpErr`, `object_getInstanceVariable`, `Block_copy` from CoreFoundation | Sequel Pro, SPMySQL | done |
| `SecKeychainItemCreateFromContent`, `SecKeychainSearchCreateFromAttributes` and `SecKeychainSearchCopyNext`, `SecAccessCreate`, trusted applications | Sequel Pro (its passwords) | done; an access list is kept with nothing to check, as Ferry's keychain asks no one |
| `WebHistoryItem`, `WebBackForwardList` | Sequel Pro's help viewer | done |
| `NSMutableArray` and `NSMutableDictionary` read from files typed as mutable | Sequel Pro | done |
| `pthread_cancel` and the cleanup handlers, `memset_pattern4`, `8` and `16`, `getlogin`, `ttyname`, `asl_set_query`, `asl_next` | MariaDB Connector/C, Sequel Pro | done; cancellation is acted on only in `pthread_testcancel` |
| libbz2's calls on a Mac `FILE`; `memory.h`, `alloca.h`, `complex.h`, `bzlib.h`, `zconf.h`, `netinet/in_systm.h`, `netinet/ip.h` | Sequel Pro, Connector/C, Gas Mask | done |

What still stops each app's files (the first error in each file), with
no framework of the apps' own built:

- **Flycut (0)**, **Spectacle (0)**, **KeyCastr (0)**, **MacPass (0)**:
  all compile, and they link and run.
- **ShiftIt (2)**: `X11/Xlib.h`, its X11 driver, left out of the NoX11
  target that was linked.
- **Gas Mask (3)**: its Swift bridging header; `SMAppService`;
  `kSCNetworkFlagsReachable`.
- **MacDown (15)**: only its libraries' headers, as in 1.225. Built as
  frameworks, they let all 36 compile, and it links and runs.
- **Sequel Pro (2)**: `SPAlertSheets.m`, in two targets, whose `void`
  method returns a value. The build compiles it, and it links and runs.
- **Hex Fiend (23)**: as in 1.225.

### Swift programs and SwiftUI (freemac 1.227, Ferry 0.51.0)

Gas Mask and Hex Fiend have Swift in them, and many newer Mac apps are
written in Swift with SwiftUI. These are the first steps.

How it fits together:

| Part | Where | What it is |
| --- | --- | --- |
| Swift's runtime and standard library | `swift/build-runtime.sh` into `frameworks/swift`; the package carries it in /usr/lib/ferry/frameworks/swift (meant from freemac 1.261; in the download only from 1.316, as the release went out without it until then) | the open-source Swift project's own, at swift-6.1.3-RELEASE, built unchanged for `x86_64-apple-macosx` with `ferry-cc` and a swift.org toolchain for Linux. It is the same kind of library as a Mac's `/usr/lib/swift/libswiftCore.dylib`, with Objective-C interoperability on |
| Loading it | `src/swiftsupport.c` | `/usr/lib/swift/libswift*.dylib`, or `@rpath/libswift*.dylib` when the app carries no copy, is served from `frameworks/swift` |
| What Swift's runtime asks of Objective-C | `src/objc/swift.c`, `src/objc/runtime.c` | classes made while the program runs are realized; class lookups go to Swift's hook first; generic classes get their names when asked. The older Swift-class bit is moved to the stable one |
| The compiler driver | `sdk/ferry-swiftc` | the toolchain's `swift-frontend`, aimed at a Mac, reading the SDK's module map and API notes; `ferry-cc` links |
| The SDK as Swift reads it | `sdk/include/*.apinotes`, `FERRY_SWIFT_NONNULL` and `FERRY_SWIFT_NULLABLE` | Swift's names for what Swift's own rules name differently, and nullability. Nullability that API notes give a method applies to all its parameters, so a method with a nullable parameter lists them all |
| The overlays | `swift/overlays`, built by `swift/build-modules.sh` | ObjectiveC, CoreGraphics and Foundation. `String`, `Array`, `Dictionary`, `Set` and numbers bridge both ways. `Date`, `URL`, `Data` and the like are, for now, the NS classes under Swift's names. AppKit has no overlay yet |
| SwiftUI | `swift/SwiftUI` | Ferry's own, drawn with Ferry's AppKit |

How Ferry's SwiftUI works: each pass works out the views' bodies again
and turns the result into a tree of plain nodes, each with a path. The
state behind `@State`, `@StateObject` and the like is kept in a slot for
that path, and the AppKit views are matched to the nodes by path, so a
control is kept from one pass to the next and only its title or value
changes. Layout is SwiftUI's: a parent proposes a size and the child
answers. Stacks share what is left among the children that can grow.
Changes are collected and drawn once per pass of the run loop. A window
grows to fit what it holds.

Programs that run (with the Swift toolchain present, in `make check`, and under X):

| Program | When run |
| --- | --- |
| `hello` | the standard library: printing, arrays, sorting, dictionaries |
| `foundation` | strings, arrays, dictionaries and numbers to and from their NS classes, `NSString`'s methods on Swift strings, a Swift `NSObject` subclass, and Swift strings, ASCII or not, as `NSDictionary` keys |
| `appkit_window` | an application delegate written in Swift, a window and a button's target and action |
| `swiftui_counter` | `@State`, `Text`, `Button`, stacks and `Toggle`. Its buttons are pressed in turn and the count changes |
| `swiftui_app` | an `ObservableObject` model, `List`, `ForEach`, `TextField`, `Picker`, `Settings` and a `MenuBarExtra`. Its window and status menu items are pressed |
| `swiftui_hosting` | `NSHostingView` in an AppKit program |
| `swiftui_grid` | `GroupBox`, `LazyVGrid`, a `Stepper` and a `Slider` with label views, a button whose label is several views, `NSLocalizedString`, gestures, `@FocusState`, and an `NSViewRepresentable` whose coordinator counts the passes |
| `mixed` | an Objective-C program using two Swift classes through the header `ferry-swiftc` wrote, the Swift built as a library beside it |

The apps surveyed (cloned from their public source; SwiftUI names
counted by one script, and the code was compiled where it could be):

| App | Swift files | SwiftUI names Ferry has | How far it got |
| --- | --- | --- | --- |
| TomatoBar | 7 | 42 of 42 | links and runs (freemac 1.230), built from its source by `ferry/apps/tomatobar.sh` (freemac 1.231), which fetches it and SwiftState, LaunchAtLogin and KeyboardShortcuts at pinned commits. Its menu bar item shows in Topline with its icon; a click opens its popover under the item (Start, the Intervals, Settings and Sounds tabs, steppers with arrows, switches, sliders, About and Quit with their shortcuts); Start starts the timer, and the time left counts down in the menu bar. About shows the About panel. At the end of an interval it sends its notification with Open and Skip, and its sounds play through `pw-play`, `paplay` or `aplay`. A few labels in Settings are cut short by a few points. Screenshot: `docs/screenshots/ferry-tomatobar.png` |
| Spaceman | 14 | 35 of 39 (no `scaledToFit`, `offset`, `ignoresSafeArea`, `Link`) | not compiled: KeyboardShortcuts, LaunchAtLogin and Sparkle are Swift packages that would have to be built first |
| Gas Mask (current source) | 23 | 51 of 57 (no `alert`, `Circle`, `onDrop`, `Link`, `NavigationSplitView`, `safeAreaInset`) | not compiled: it imports Combine (3 files), MASShortcut, Sparkle and UniformTypeIdentifiers |
| Maccy | 120 | 71 of 97 | not tried: `@Observable` and the Observation module, SwiftData, Defaults and seven other packages, animations and shapes |
| Ice | 116 | 82 of 106 | not tried: Combine in 34 files, shapes and paths, preference keys, ScreenCaptureKit and the private window server calls |

The Swift in the two apps of the nine that have it:

- **Hex Fiend** (4 files in the app, Cocoa and Foundation only):
  compiled with its bridging header, which brings in all of the HexFiend
  framework's headers and the app's. Since freemac 1.230 all four files
  compile with no errors and no warnings (in 1.227 the Swift stopped at 14
  places, among them `@MainActor`, `DispatchQueue`, `JSONSerialization`
  and `NSColor.usingType`). The app as a whole has not been linked or run.
- **Gas Mask** (23 files in its current source, 16 of them SwiftUI): its
  windows are SwiftUI views that its Objective-C opens through
  `NSHostingController`, which Ferry has. It also needs Combine, its
  MASShortcut and Sparkle frameworks seen from Swift, and the six SwiftUI
  names above.

Both apps' Objective-C files import the header their Swift makes
(`HexFiend_2-Swift.h`, `GasMask-Swift.h`). `ferry-swiftc` can now write
that header, once the Swift compiles.

### The apps' windows (freemac 1.228, Ferry 0.52.0)

Each app was built again from the same source with this round's
`ferry-ibtool` and run under X with no desktop, with input from XTest;
Flycut's shortcut was pressed through a stand-in for freemac's desktop.
No source file's result changed, and the survey wasn't run again; the
table under "Sequel Pro" stands.

| App | What was wrong | Why | Now |
| --- | --- | --- | --- |
| MacPass | The inspector ran off the window's right edge, the entry list and the outline started part way down, and a group's entry count was missing | `ferry-ibtool` left a xib's constraints out. The split view controller's split view wasn't held to its view when MacPass turned off its autoresizing mask, a pane's minimum thickness wasn't kept, and the solver moved panes the split view had placed | The outline with its counts, the entry list and the inspector with its tabs fill the window, each at least its minimum width. The inspector opens at its 200-point minimum, narrower than its tabs and its password row need, which a Mac would widen it for |
| MacDown | A grey band across the top of the window, with the editor and preview under it at the xib's frames | `ferry-ibtool` made no toolbar and left the constraints out | The toolbar shows its items with their pictures, and the editor and preview fill the window. The layout pull-down shows no picture: MacDown takes out the empty item that holds it |
| KeyCastr | Sparkle's window was too tall, with its content at the bottom, and the app's icon was a grey square | Sparkle's prompt is laid out by constraints in a stack view, which `ferry-ibtool` left out, and the window couldn't shrink to them. KeyCastr's `.icns` files hold only JPEG 2000 pictures, which GdkPixbuf doesn't read | The window is 437 by 171 points, the size of its content, with the icon drawn |
| Spectacle | The accessibility window seemed shorter than its content | Its nib makes it 780 by 360 points, unresizable, with the picture under its buttons reaching past its bottom edge | As on a Mac; nothing changed |
| ShiftIt | `AUTHORIZATION_INFORMATIVE_TEXT_10_9` shown in place of its text | The "ShiftIt NoX11" target, the one built, copies no `Localizable.strings` | The build script takes it from the ShiftIt target; Ferry's lookup was right |
| Flycut | Pressing its shortcut under X showed nothing, and the app was killed for its memory | Ferry sent `-update` to the windows on every turn of the run loop. Flycut's bezel sets its background colour in `-update`, which asked for a redraw, so it was updated and drawn again without end, with nothing given back between turns | `-update` goes out once after each event, and the bezel shows its rounded pattern with "Empty" in it. Since 1.229 Ferry places it under X, centred as on a Mac |
| Sequel Pro | Its spinner stayed in the connection form after "Connection failed!" | `ferry-ibtool` read `displayedWhenStopped` the wrong way round | The spinner shows only while it spins, and the help button is a round "?" |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| a xib's constraints, hugging and compression resistance, and `translatesAutoresizingMaskIntoConstraints` in compiled nibs | all seven | done |
| a window's content size held at `NSLayoutPriorityWindowSizeStayPut`, within its content minimum and maximum | KeyCastr (Sparkle), MacPass | done; the window keeps its top left corner |
| `NSStackView`'s intrinsic size and hugging from its views; views laid out by constraints measured by their fitting size | KeyCastr (Sparkle), MacPass | done |
| `NSSplitViewController`'s split view held to its view; a pane kept within its item's thickness | MacPass | done |
| toolbars in xibs: items, images, views, sizes, actions, default items and the delegate | MacDown | done; a toolbar item without an image takes its view's |
| `-[NSWindow update]` once after each event; `setWindowsNeedUpdate:` | Flycut | done |
| pattern colours as a window's background | Flycut | done |
| an image-only button, the round help button, the inline badge, a field's border and bezel turning each other off | Sequel Pro, MacDown, MacPass, Flycut | done |
| JPEG 2000 pictures in `.icns` files | KeyCastr | done, through this system's OpenJPEG, which is optional |

### The apps' nibs and windows (freemac 1.229, Ferry 0.53.0)

Each app was built again from the same source with this round's
`ferry-ibtool` and run under X with no window manager, on a 1280 by 800
screen, with input from XTest; Flycut's shortcut was pressed through a
stand-in for freemac's desktop. No source file's result changed, and the
survey wasn't run again; the table under "Sequel Pro" stands.

| App | What was wrong | Why | Now |
| --- | --- | --- | --- |
| MacPass | The inspector opened at its 200-point minimum, its tabs cut off at "Autotype" and its password field a few points wide. The window opened at the top left. The unlock window had no key file control, and the notes, the icon picker, the expiry date picker and the password strength indicator came without their attributes | The split view controller shared the panes out in the 480 points of its nib's view, before MacPass gave it the window's width. `ferry-ibtool` made path controls, text views, collection views, date pickers and level indicators as empty views of their class | The inspector is 278 points wide, as in its nib, with its tabs and its password row whole, and the entry list takes the rest. The window opens part way in from the top left, as its xib places it. The key file control shows under the password field, and the other controls come with their attributes |
| Sequel Pro | The connection window opened at the top left. Its text views, the filter's rule editor, the export dialog's matrix and the combo box cells came without their attributes, and the fields' formatters were left out | `ferry-ibtool` made these elements as empty views of their class and dropped formatters, and Ferry didn't place windows under X | The window opens where its xib places it. The text views keep their text, fonts and colours, the matrix its cells, the combo boxes their items, and the fields their formatters |
| Flycut | The accessibility alert and the bezel opened at the top left | The X server puts a window there when nothing places it, and Ferry didn't move windows | Both are centred: the alert by Ferry, and the bezel where Flycut sets its frame, the middle of the screen, which Ferry now moves the window to. The text view and formatters in its main nib come with their attributes |
| ShiftIt | The authorization alert opened at the top left. Its preferences' two matrices had no cells | Ferry didn't move windows under X; `ferry-ibtool` made matrices empty | The alert is centred across the screen and kept on it, its top first, since it is 593 points tall. The matrices have their cells |
| KeyCastr | Sparkle's prompt and the key display opened at the top left. The composition view in its main nib was an empty view, and a duration formatter in ShortcutRecorder's inspector was left out | As for the others | The prompt opens near the middle of the screen, where its xib places it, and the key display along the bottom, where KeyCastr places it |
| Spectacle | The accessibility window opened at the top left | Ferry didn't move windows under X | It opens at the place its nib gives it. Its xib keeps no initial position, so its frame is used as it is, as on a Mac |
| MacDown | The editor's text view, the preview's web view and the path control in its preferences came without their attributes | `ferry-ibtool` made them as empty views of their class; MacDown sets up its editor and preview itself | They come with their attributes. Its window fills the screen, so it looks as it did |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| text views, web views and their preferences, matrices, level indicators, date pickers, path controls, collection views and their items, rule editors, plain controls, Quartz Composer views, formatters, table columns' data cells, cells and formatters at the top level, in compiled nibs | all seven, and Sparkle | done |
| a text view's `value` and `attributedString` bindings, a matrix's button cells bound by `value`, `NSAttributedStringBinding`, `NSDataBinding` | Sequel Pro, MacPass, ShiftIt | done; the test binds both, the apps' own bindings weren't counted |
| a split view controller's panes shared out once in a window, and never thinner than their content | MacPass | done |
| windows placed under X11: `center`, `setFrame:`, `cascadeTopLeftFromPoint:`, a xib's initial position, a document's windows cascading, a titled window kept below the top of the screen, a move the user makes coming back into the frame, frames saved and restored under an autosave name | all seven | done; Wayland's compositor still places windows |
| an alert run modally kept on the screen | ShiftIt | done |
| a block as a JavaScript function; `JSManagedValue` holding its object weakly; `JSVirtualMachine`'s managed references | none of the seven | done |

### Itsycal and Gas Mask (freemac 1.232, Ferry 0.56.0)

Itsycal was cloned at its newest commit, with MASShortcut 2.4.0 and
Sparkle 1.27.1, and built with Ferry's SDK: all 36 of its files compile,
and Sparkle's with ARC and its build settings, less its binary-delta
files and with its ed25519 code compiled in. It was run under X with no
window manager on a 1280 by 800 screen, in a home of its own holding a
calendar file with ten events and a reminders list, and its status item
was clicked through a stand-in for freemac's desktop. Gas Mask was cloned
too; its Growl framework didn't compile, and the round was wound down
before it was taken further. Hammerspoon, Vienna and CocoaRestClient
were looked at as later candidates.

| App | What was wrong | Why | Now |
| --- | --- | --- | --- |
| Itsycal | It wouldn't link: no EventKit, and newer AppKit, Foundation and Core Animation names missing | Ferry had no EventKit, and the app is written for recent macOS | It links and runs, and its status item shows its window |
| Itsycal | The window was 16 to 78 points wide, its month cut off | The month title hugs its text at priority 1; the solver held its width at zero while any weaker wish broke, and the window took the width | The window is the width of its month, at the top right of the screen under the menu bar |
| Itsycal | Clicking the status item raised an exception | It reads an event's `participationStatus` by key, which Ferry's EventKit didn't answer | The status is the user's own among the event's attendees |
| Itsycal | The agenda never showed | `preferredContentSize` changed nothing, and `viewDidLayout`, where the agenda asks for its height, was never sent | The agenda shows under the month, with each day's events and reminders. It appears a few seconds after the click: the window's constraints, with the agenda's rows in them, are solved 22 times, 3.9 seconds in all (see "The apps rebuilt by recipes") |
| Gas Mask | It doesn't compile | Its Growl framework, built from source, uses `CFPropertyListFormat`, `kCFAllocatorMalloc` and `AliasHandle`, which Ferry's headers lack, and declares a type its own way that the SDK declares another | Not done |

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| EventKit: the event store on Tide's calendar and Nudge's reminders files, calendars and sources, events and reminders with their dates, repeats, alarms and attendees, predicates, saves and removals, change notifications, access asked per app | Itsycal | done; birthdays, subscribed calendars and invitations aren't |
| the layout pass before a window draws, with `viewWillLayout` and `viewDidLayout`; `preferredContentSize` as constraints; the safe-area guide following its insets | Itsycal | done |
| the solver letting go of a zero size held against a weaker wish; a constant set to its own value changing nothing | Itsycal | done |
| `NSPredicateEditor` and `NSPredicateEditorRowTemplate`, in code and in nibs | Gas Mask | done; Gas Mask doesn't link to use it |
| Core Audio's default devices, their names, volume and mute, through AudioToolbox's header | the surveyed apps | done, through pactl or wpctl |
| safe areas, display links, window occlusion, symbol configurations, menu section headers, system fill colours, scroll phases, `refusesFirstResponder`, the application's will-become and will-resign notifications, older cell and field calls, a layer's corner curve, `NSDateIntervalFormatter`, `localizedStandardCompare:`, the tags key, reachability flags | Itsycal, Gas Mask | done |

### The apps rebuilt by recipes (freemac 1.236, Ferry 0.60.0)

Each app that has run under Ferry is built by a script in `ferry/apps/`,
which fetches it and what it uses at pinned commits and builds them with
Ferry's SDK (see `ferry/apps/README.md`). The Objective-C apps are built
from their Xcode projects by `ferry/apps/xcode.py`, Ferry's own reader of
the project file. Each app was built that way and run under X with no
window manager on a 1280 by 800 screen, with freemac's Topline as the menu
bar, given input with XTest.

| App | Built from | What it shows | Changed this round |
| --- | --- | --- | --- |
| Flycut | its source, with MJCloudKitUserDefaultsSync | the accessibility alert; its status menu (Search, Clear All, Merge All, Preferences, About, Quit); its preferences with their toolbar | nothing |
| Spectacle | its source, with Sparkle 1.22.0 | with the accessibility grant, its status menu of moves; its preferences with the shortcut recorders | nothing |
| ShiftIt | its "ShiftIt NoX11" target, Sparkle 1.22.0 and the ShortcutRecorder its repository carries | "Start ShiftIt automatically?", then its status menu of positions | nothing |
| KeyCastr | its source, with ShortcutRecorder, Sparkle 2 (its submodules) and its three visualizer plug-ins | Sparkle's "Check for updates automatically?" at 437 by 171, and its status item. Its key display, a clear window, is a light bar across the foot of the screen: with no compositor, X can't show it through | nothing |
| MacPass | its source, with KeePassKit, KissXML, TransformerKit, HNHUi, DDHotKey and Sparkle 2.6.4 | its plug-in update question; its welcome window with the icon, "Welcome to MacPass", Open Database and Create Database, and its recent documents; Create Database opens the document window with its groups, entries and inspector | the welcome window had only its icon, too big: a stack view sized the 128-point image view to its picture, and its title, cut off, was wider in Ferry's font than the stack. Now as on a Mac |
| MacDown | its source, with hoedown, LibYAML, handlebars-objc (its parser made with bison and flex), MASPreferences, PAPreferences, JJPluralForm, M13OrderedDictionary, Prism and Sparkle 1.22.0 | its contributing guide, highlighted in the editor and rendered in the preview, with its toolbar | nothing |
| Itsycal | its 0.29.0 source, with MASShortcut 2.4.0 and Sparkle 1.27.1 | the month with today ringed and the agenda of the coming days | the video-call button showed on every agenda row: Itsycal hides it in a grid view's cell, and the grid view unhid every view of a row it showed. It shows now only for an event with a meeting link |
| TomatoBar | its source and its three Swift packages | its popover with Start, the intervals and the menu | nothing |
| Sequel Pro | no recipe yet | not run | |

Sequel Pro's recipe needs MariaDB Connector/C built for Ferry, with its
hashes over CommonCrypto, and its preference defaults written again with
Ferry's archiver, as freemac 1.226's build did; that build's scripts were
lost with its scratch space.

Itsycal's window still appears seconds after the click. Opening it solves
the window's constraints 22 times, 3.9 seconds in all. The large solves
are of 1064 rows over 450 variables, and each takes 80 rounds that hold
one broken inequality at a time, then a pass that tries letting go of
each: about 160 eliminations of some 2 milliseconds, 300 to 420
milliseconds a solve. Starting from the inequalities held in the window's
last solve, or holding all the broken ones of a priority at once, would
cut the rounds; solving the window fewer times as the agenda's rows come
in would cut the rest.

What was added:

| Calls | Apps | Now |
| --- | --- | --- |
| a stack view's views held to their own width and height constraints; its width across from the widest view with a width of its own | MacPass | done |
| a grid view hiding and showing only the views of the rows and columns it hides | Itsycal | done |

### FFmpeg's libraries and tools (freemac 1.233, Ferry 0.57.0)

FFmpeg 8.0.1 and 6.1.1 were built from their release tarballs with
`ferry/apps/ffmpeg.sh` as Intel Mac dylibs (libavutil, libavcodec,
libavformat, libavfilter, libavdevice, libswscale, libswresample, with
`@rpath` install names) and the `ffmpeg` and `ffprobe` tools. OBS needs
8.0; VLC 3.0.24 builds against 6.1.1. Only FFmpeg's own software codecs
are in: no VideoToolbox or AudioToolbox, and no x264, libvpx or libopus;
zlib and bzip2 come from this system. libavutil links CoreFoundation, as
it does on any Mac.

Run under Ferry, both decode four test clips (H.264 with AAC, VP9 with
Opus, Theora with Vorbis, VP8 with MP3) with `ffmpeg -i FILE -f framemd5 -`
to the same frame MD5s, stream by stream, as this system's Linux FFmpeg
6.1.1; 6.1.1's whole output is byte for byte the same, and 8.0.1's
differs only in the line naming its version. Each also gives the same
output as a Linux build of its own version for decoding on 1, 2, 4 and 8
threads, for eight encoders, for MP4, MOV, Matroska, MPEG-TS, FLV and HLS
files, for input from a pipe and for `ffprobe -show_frames`, and for a
lavfi filter graph (with 8.0.1, up to where the Linux build's audio also
changes from run to run). Ctrl-C ends a recording cleanly, as on Linux.

| Calls | Who | Now |
| --- | --- | --- |
| `posix_spawn`, `posix_spawnp`, file actions (open, close, dup2, inherit, chdir, fchdir) and attributes (flags, signal mask and defaults, process group, `POSIX_SPAWN_CLOEXEC_DEFAULT`); a Mac program as the child runs through Ferry | OBS, VLC | done; `POSIX_SPAWN_SETEXEC` and `START_SUSPENDED` answer `ENOTSUP` |
| `glob`, `globfree`, `fnmatch`, with the Mac's `glob_t` and flag numbers | OBS, VLC | done; `GLOB_ALTDIRFUNC`'s directory calls aren't used |
| `mach_wait_until` | OBS | done |
| `backtrace`, `backtrace_symbols`, `backtrace_symbols_fd`: Mac code's frame pointers followed, each frame named by its image and symbol in a Mac's format, in place of this system's, which found no Mac frames | VLC, OBS | done; the walk stops at a frame of Ferry's own without a frame pointer |
| `tcgetattr`, `tcsetattr` (with `TCSASOFT`), `cfmakeraw`, `cfget`/`cfset` speeds, `tcflush`, `tcflow`, `tcdrain`, `tcsendbreak`, `tcgetpgrp`, `tcsetpgrp`, `tcgetsid`, with a Mac's `struct termios` and BSD's numbers; `posix_openpt`, `grantpt`, `unlockpt`, `ptsname` | FFmpeg's `ffmpeg` (single keys), terminal apps | done; on Linux a pseudo-terminal stays CS8 without parity |
| `getrusage`, with `ru_maxrss` in bytes as on a Mac | FFmpeg's `-benchmark` | done |
| `struct rusage` in the SDK's `sys/resource.h` | FFmpeg | done |
| loading plugins: `dlopen` by path from several threads, `@rpath` and `@loader_path` in plugins, `-undefined dynamic_lookup` bundles, weak imports, `dladdr`, a plugin whose library is gone | VLC, OBS | done, with no change to Ferry's loader; libraries are never unloaded |

### Sound: Core Audio and Audio Toolbox (freemac 1.234, Ferry 0.58.0)

Ferry's Core Audio plays and records through this system's sound server,
PulseAudio or PipeWire's PulseAudio server, which it reaches through
libpulse when a program first asks for a device. VLC's sound out (its
`auhal` module) and OBS's audio capture and monitoring were read for
the calls and properties they use, from their source; neither app was
run. AudioToolbox and AudioUnit are served by the Core Audio library.

| Calls | Apps | Now |
| --- | --- | --- |
| the HAL's objects and properties: the system object, its devices and their streams, with names, UIDs, formats, rates, buffer sizes, latency, channel layouts, data sources, hog mode, volume and mute; listeners as procs and blocks | VLC, OBS | done; a device's rate and buffer size are what the program asks for, and the server converts to its own |
| devices from the server: sinks as outputs, sources as inputs, monitors as inputs that are never the default; devices that come and go, and default devices set and followed | VLC, OBS | done |
| a null device when there is no server, which plays into a file or to its own loopback in real time | tests | done |
| IO procs, host time | VLC (pass-through) | done for linear PCM; no compressed formats reach a device |
| HALOutput and DefaultOutput units with render callbacks, HALOutput recording with `AudioUnitRender`, channel maps, the volume parameter | VLC, OBS | done |
| audio queues for output and input | OBS (monitoring) | done for linear PCM, interleaved; from 1.317 output queues also play compressed packets (AAC, Apple Lossless, FLAC, MP3, AC-3, Opus and the rest the converters decode), with their magic cookies |
| audio converters | OBS | done for linear PCM to linear PCM; from 1.264 AAC, Apple Lossless, FLAC and Opus encoded, and those with MP3, MP2, MP1, AC-3, E-AC-3, IMA4, µ-law and A-law decoded, through this system's FFmpeg; other formats answer `kAudioConverterErr_FormatNotSupported` |
| Audio File Services and Extended Audio File Services, from 1.317 | apps that open or save sound files | reading WAVE (with RF64 and extensible), AIFF, AIFC, CAF, MP3, MP2, MP1, AAC in ADTS, MPEG-4 audio (.m4a, .mp4, .m4b) and FLAC; writing WAVE, AIFF, AIFC, CAF and .m4a (AAC or Apple Lossless). Extended files hide an encoder's priming and seek to the frame. Tried with files from this system's FFmpeg and LAME, and the files written open in FFmpeg. No user data chunks (markers, regions) yet |
| Audio Format Services' channel layouts | VLC | done |
| the default devices' volume and mute, from 1.232 | Itsycal | done, through libpulse in place of pactl and wpctl; the null device has no volume |

### OpenGL, Core Video and IOSurface (freemac 1.235, Ferry 0.59.0)

VLC's video output (`modules/video_output/caopengllayer.m` and
`macosx.m`) and OBS's (`libobs-opengl/gl-cocoa.m`) draw with OpenGL into
views and layers, and move frames in Core Video pixel buffers on
IOSurfaces. Ferry now has all of that, drawn with this system's OpenGL.

| Calls | Apps | Now |
| --- | --- | --- |
| CGL: pixel formats (legacy, 3.2 core, 4.1 core), contexts and sharing, current context per thread, locks, parameters (swap interval, backing size), `CGLFlushDrawable`, `CGLTexImageIOSurface2D`; every `gl` call of `<OpenGL/gl.h>`, `<OpenGL/gl3.h>` and their extensions passed to this system's libOpenGL or libGL | VLC, OBS | done, on EGL; the libraries are opened when a program first asks for a pixel format, so programs that don't draw don't need them |
| `NSOpenGLPixelFormat`, `NSOpenGLContext` (`setView:` from any thread, `update`, `flushBuffer`, `makeCurrentContext`, `CGLContextObj`), `NSOpenGLView` (`prepareOpenGL`, `reshape`, `update`, `drawRect:` with its context current), `wantsBestResolutionOpenGLSurface` | OBS, VLC | done |
| `CAOpenGLLayer`: `canDrawInCGLContext:`, `drawInCGLContext:` with the viewport set, `copyCGLPixelFormatForDisplayMask:`, `copyCGLContextForPixelFormat:`, `display` from any thread, `asynchronous`; `visibleRect`, `scrollPoint:` | VLC | done |
| `CVDisplayLink`: create for displays or a display, output callback or handler, start, stop (also from its callback), running, current display, nominal and actual period, time stamps | OBS, VLC | done, at the display's rate (60 Hz, or `FERRY_REFRESH_RATE`), shared with `CADisplayLink` |
| `CVPixelBuffer` and its pool: create (also with bytes, planar bytes or an IOSurface), lock, base address and planes, extended pixels, IOSurface, attachments, the creation keys, pixel format descriptions; BGRA, ARGB, RGBA, 2vuy, yuvs, 420v, 420f, y420, f420, 2101010, half-float RGBA and more | OBS, VLC | done |
| `CVOpenGLTextureCache` and `CVOpenGLTexture` (rectangle textures of a buffer, flipped, clean coordinates); `CVImageBuffer` sizes, clean rect and colour space | VLC | done; planar buffers are refused, as on a Mac, so VLC's OpenGL converter uploads planes itself |
| IOSurface: create, lookup by ID, lock, base address and planes, bytes per row, element sizes, use count, values | OBS | done, in the program's memory: surfaces aren't shared with other processes |
| `CGDisplay*` calls for display IDs and modes | OBS | being written for OBS in `appkit/CGDirectDisplay.m` |

How it draws: each context renders into an offscreen EGL buffer. A flush
reads it back with `glReadPixels` (BGRA) and a view or layer paints the
frame through Core Graphics, so OpenGL's drawing shows in any window,
under X, Wayland or none. That costs CPU on every frame. On a
4-core machine with Mesa's llvmpipe, a 1920 by 1080 frame takes about
3.5 ms to flush (2.4 ms of it the read back) and about 2 ms to paint;
uploading a 1080p BGRA IOSurface to a texture takes 0.8 ms. So 1080p at
60 frames a second uses about a third of one core for the copies alone,
on top of the rendering; 720p uses less than half that. A GPU driver
makes the rendering quicker but not the copies. `CGLTexImageIOSurface2D`
copies the surface when it's called, so later writes to the surface need
another call. Each context's swap interval paces its flushes to the
display's rate. Without OpenGL (no libEGL.so.1, or no display it can
use), Ferry says so once on stderr, `CGLChoosePixelFormat` returns
`kCGLBadDisplay`, the AppKit and Core Animation classes give nil or draw
nothing, and pixel buffers and display links still work.

Tests: `corevideo_pixelbuffer`, `corevideo_displaylink`, `opengl_cgl`,
`opengl_iosurface`, `opengl_view`, `opengl_layer` and `opengl_missing`.
The OpenGL ones run when OpenGL makes contexts here and are skipped
otherwise. With `FERRY_TEST_SHOTS` set to a folder, `opengl_view` and
`opengl_layer` save pictures of their windows there.

### A faster Auto Layout solver (freemac 1.237, Ferry 0.61.0)

The solver gives the same answers as before, faster. Rows still go into the
elimination in priority order, but it is sparse and only goes forward: a row
never changes once it is in, so when an inequality is made active or let go
only the rows after it are gone through again, and of those only the ones
that meet an unknown whose settling row changed. Fitting sizes asked for
while a window's constraints are gathered (a stack view asks for each of its
views' sizes and how firmly they hold them, again and again) are worked out
once each. Answers are rounded to about a millionth of a point, so the order of the
arithmetic no longer shows in a frame.

| Window | Before | Now |
| --- | --- | --- |
| the benchmark (`tests/appkit/layout_bench.m`): 245 views, 893 constraints, 1,396 rows and 480 unknowns an axis, four layouts | 7.2 s, its biggest solve 1.95 s | 0.1 s, its biggest solve 7.5 ms |

Every frame in Ferry's tests, and every fitting size asked for in them, is
the same as before.

### Screen capture: ScreenCaptureKit, CGDisplayStream and the window list (freemac 1.238, Ferry 0.62.0)

OBS Studio's mac-capture plugin records displays, windows and apps with ScreenCaptureKit on macOS 12.3 and later, and with CGDisplayStream and the window list before that. Ferry now has both, reading the X server's screen and windows.

| Calls | Apps | Now |
| --- | --- | --- |
| `SCShareableContent` (`getShareableContentWithCompletionHandler:`, `…ExcludingDesktopWindows:onScreenWindowsOnly:`, `…OnScreenWindowsOnlyBelowWindow:`, `…AboveWindow:`, `getCurrentProcessShareableContentWithCompletionHandler:`, `infoForFilter:`), `SCDisplay`, `SCWindow`, `SCRunningApplication` | OBS | done under X11: the X screen is display 1; windows come front to back from `_NET_CLIENT_LIST_STACKING` or `_NET_CLIENT_LIST`, or the root's children with no window manager, with `_NET_WM_NAME`, `_NET_WM_PID` and `WM_CLASS`; the app's own keep their window numbers |
| `SCContentFilter` (a desktop-independent window; a display excluding windows, including windows, including or excluding applications with exceptions), `SCStreamConfiguration` (size, `minimumFrameInterval`, `pixelFormat` 'BGRA', 'l10r', '420v', '420f', `queueDepth`, `showsCursor`, `scalesToFit`, `preservesAspectRatio`, `sourceRect`, `destinationRect`, `backgroundColor`, `colorMatrix`, `capturesAudio`, `sampleRate`, `channelCount`) | OBS | done; windows left out are painted with the background colour, since what's under them can't be read |
| `SCStream`: `addStreamOutput:type:sampleHandlerQueue:error:`, `removeStreamOutput:type:error:`, `startCaptureWithCompletionHandler:`, `stopCaptureWithCompletionHandler:`, `updateConfiguration:`, `updateContentFilter:`, `synchronizationClock`, `SCStreamDelegate`'s `stream:didStopWithError:`; `SCScreenshotManager` | OBS | done: each frame a `CMSampleBuffer` on the host clock with an IOSurface-backed `CVPixelBuffer`, and `SCStreamFrameInfo` Status, DisplayTime, ScaleFactor, ContentScale, ContentRect and ScreenRect; audio as non-interleaved float from the sound server's monitor, the app's own sound included (`excludesCurrentProcessAudio` can't be honoured); no microphone output |
| Core Media: `CMSampleBuffer` (create from block buffers or image buffers, copies, timing, sizes, readiness, invalidation, attachments, the sample attachments array, audio buffer lists), `CMFormatDescription` (video from an image buffer, audio from an ASBD), `CMBlockBuffer`, `CMClockGetHostTimeClock` | OBS | done |
| `CGDisplayStreamCreateWithDispatchQueue`, `CGDisplayStreamStart`, `CGDisplayStreamStop`, the handler's frame status and IOSurface, `CGDisplayStreamUpdateGetRects`, `CGDisplayStreamUpdateGetDropCount`, `kCGDisplayStreamSourceRect`, `…ShowCursor`, `…MinimumFrameTime`, `…QueueDepth`; `CGDisplayCopyDisplayMode` and the display mode calls | OBS (older macOS) | done |
| `CGWindowListCopyWindowInfo` and `CGWindowListCreateImage` for other apps' windows and the screen; `CGPreflightScreenCaptureAccess`, `CGRequestScreenCaptureAccess` | OBS, screenshot tools | done under X11, once the user has said yes; other apps' windows are numbered from 0x40000000 |
| Wayland | | not yet: capture needs the ScreenCast portal and PipeWire there, and says so; `FERRY_CAPTURE=x11` reads Xwayland or another X server instead |

The user is asked once whether an app may record the screen, with freemac's own question (`freemac-allow-control --kind screen-recording`); the answers are kept in `~/.config/freemac/screen-recording.json`. Until then ScreenCaptureKit answers `SCStreamErrorUserDeclined`, the screen's and other apps' pictures are `NULL`, and the window list shows other apps' windows only to an app allowed to control them.

OBS Studio 33 starts and opens its main window (freemac 1.239, Ferry 0.63.0): it had stopped at once because libobs asks for the computer's own Application Support folder (`NSLocalDomainMask`), and Ferry answered only the user's. The local domain is now `/Applications`, `/usr/local/share` and `/var/cache`, and the system domain `/usr/share`.

### Screen capture on Wayland: the ScreenCast portal and PipeWire (freemac 1.240, Ferry 0.64.0)

ScreenCaptureKit, CGDisplayStream and the window list's pictures now work on Wayland too, through the xdg-desktop-portal ScreenCast portal and PipeWire, as OBS Studio's mac-capture plugin needs on freemac's Wayfire desktop.

| Calls | Apps | Now |
| --- | --- | --- |
| `SCShareableContent`, `SCDisplay`, `SCWindow`, `SCRunningApplication` | OBS | done on Wayland: under Wayfire the displays are its outputs and the windows its views, with their apps and process ids; elsewhere the displays come from wl_output and the window list has one entry for the window the user picks in the portal's dialog |
| `SCStream`, `SCScreenshotManager`, `CGDisplayStream`, `CGWindowListCreateImage` of the screen and of other apps' windows | OBS, screenshot tools | done on Wayland: each stream starts a portal session, so the portal's dialog shows as it starts (and is skipped where the portal takes the restore token kept from last time); the user saying no there stops the stream with `SCStreamErrorUserDeclined`; the pointer comes as metadata and is drawn as `showsCursor` says, or is drawn in by the compositor where the portal can't send it apart; a portal that records only displays still gives a window, cut from its display |
| `CGWindowListCopyWindowInfo` | OBS | other apps' Wayfire windows are now listed to an app allowed to record the screen, as under X11 |
| DMA-BUF streams | | not yet: a portal that offers only DMA-BUF buffers is said once, and nothing comes |

On Wayland the user is asked twice the first time: freemac's own screen-recording question, then the portal's dialog, which is the compositor's. `FERRY_CAPTURE=x11` still reads Xwayland instead.

## What the apps need most

Counted over the nine apps:

1. **More views**: done for the ones every app's nibs use. Split views
   and tab views came in 1.155; table and outline views, which stopped Gas
   Mask and most likely Sequel Pro, in 1.159; `NSPopUpButton`,
   `NSToolbar`, `NSSegmentedControl`, `NSSearchField` and `NSStackView` in
   1.164. Split view and tab view controllers, which MacPass builds
   its windows on, came in 1.210 with `NSGradient` and `NSShadow`, the
   drawing classes six of the apps use. Collection views and rulers, which MacPass and Sequel Pro use, came in 1.212. Tracking areas and cursors, which four of the apps use, came in 1.213, with shadows drawn and `NSAnimation`. In 1.219 a search of the apps' source added the calls they make next (child windows, login items, file calls, encodings). In 1.221 and 1.222 each app's source was compiled against Ferry's SDK and what it stopped at was added, most-used first. In 1.223 Flycut, Spectacle and ShiftIt were linked into bundles with Ferry's SDK and run, each showing its status item, its menu and its windows. In 1.224 their global shortcuts were pressed through freemac's desktop, and Spectacle's and Flycut's did what they do on a Mac; asset catalogues were compiled, so Spectacle's status item shows its picture; and KeyCastr became the fourth app to link and run. In 1.225 MacPass and MacDown became the fifth and sixth, with the frameworks they bring built from their source: MacPass opens and unlocks a KeePass database and shows its entries, and MacDown renders Markdown in its preview and opens its preferences window, whose xib, in the older format, `ferry-ibtool` now reads. In 1.226 Sequel Pro became the seventh, with its MySQL framework built against MariaDB Connector/C, built from its source, and the older AppKit, Foundation and keychain names its files stopped at: it shows its connection window, and Connect reaches the client library, which reports that no server answers. Counted over the same clones, 582 of 627 files now compile (543 before), and the table under "Sequel Pro" lists what stops the rest. In 1.228 the seven apps' windows were laid out and drawn as on a Mac: the constraints in their xibs reach their nibs, a window's size gives way to them, and MacDown has its toolbar, Flycut its bezel and KeyCastr its icon (see "The apps' windows"). In 1.229 every element in the seven apps' xibs became its own class, with its attributes (text views, web views, matrices and ten more kinds, 136 elements in all), MacPass's inspector opened at the width of its nib, and under X windows were placed as on a Mac, centred, cascaded or where their nibs put them, rather than at the top left (see "The apps' nibs and windows"). Gas Mask and Hex Fiend also have Swift in them; Ferry builds Swift since 1.227, but neither links yet (built from source; Hex Fiend's official download runs since 1.270). In 1.232 Itsycal, a menu-bar calendar, became the ninth (TomatoBar, in 1.230, was the eighth), with MASShortcut and Sparkle built from their source and a new EventKit on freemac's own calendar and reminders: its status item opens the month with today ringed and its events marked, and the agenda under it lists the coming days' events and reminders (see "Itsycal and Gas Mask"). Gas Mask, the tenth, still doesn't link: the Growl framework it brings stopped at older Core Foundation and Carbon names before the round was wound down.
2. **`NSStatusBar`/`NSStatusItem`**: four of the apps live in the menu bar
   (Flycut, ShiftIt, Spectacle, Gas Mask). Done in 1.157, as items in
   freemac's menu bar.
3. **The document classes** (`NSDocument`, `NSDocumentController`):
   MacPass, MacDown, Sequel Pro. Done in 1.167, and autosaving in
   (1.178); versions are still left out.
4. **Foundation's `NSThread`, `NSTask`/`NSPipe`/`NSFileHandle` and
   `NSXMLDocument`** (each used by five or more of the apps). `NSTask`,
   `NSPipe` and `NSFileHandle` came in (1.194), with `NSXMLParser`, which
   some apps use instead of `NSXMLDocument`; `NSXMLDocument` came in
   1.197 and `NSThread` in 1.202. `NSIndexSet`
   came in 1.159, `NSAlert` and `NSWorkspace` in 1.167, and `NSInvocation`
   with message forwarding, `NSJSONSerialization` and `NSDateFormatter`
   (English only, with `NSTimeZone` and a minimal `NSLocale`) in
   (1.170), and `NSCalendar`, `NSNumberFormatter` and the other
   formatters in (1.173).
5. **Updaters**: three apps' Sparkle frameworks check the Mac's version
   file or the app's code signature at start. Done in (1.200): Ferry
   serves a version file of its own (macOS 14.7, the same version that
   `NSProcessInfo`, `Gestalt` and `uname` report), an app's check of its
   own signature passes, and the Security framework's keychain and trust
   calls are there for what comes after. Next is running the three apps
   again to see what Sparkle asks for next.
6. **Threads**: done in 1.202. Programs run on real threads (`NSThread`,
   pthreads, dispatch's worker threads and concurrent operation queues),
   with AppKit kept to the main thread. Next is running the apps again to
   see whether any of them relied on Ferry having one thread.
7. **Other programs**: `NSDistributedNotificationCenter` and `NSRunningApplication` (Flycut, Sequel Pro) came in 1.213, between Ferry programs. `NSAppleScript` (KeyCastr, Spectacle) is there, and since 1.326 runs its scripts through Ferry's own AppleScript (`osascript`).

Global hotkeys and moving other apps' windows came in freemac 1.215 (Ferry 0.41.0), through Strata and Wayfire's IPC. Reading other apps' key presses in general (KeyCastr) stays out of reach by design on Wayland.

## Trying an app yourself

```sh
ferry "Some App.app"
FERRY_VERBOSE=1 ferry "Some App.app"   # every library, missing call and class
ferry SomeApp.pkg                      # or .dmg: Ferry's Installer
```

Ferry prints what it leaves out on the way; the last line before it
stops says why.
