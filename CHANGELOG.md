# Changelog

## Unreleased

### Security, permissions and startup checks

- **Security.** A new section between Network and Assistant checks macOS's built-in protections (FileVault, Gatekeeper, System Integrity Protection, XProtect, security updates, the firewall and stealth mode), inspects what starts by itself with code-signing status, runs an on-demand local security check, and lists apps granted Full Disk Access, Screen Recording, Accessibility and Input Monitoring.
- **Command line and agents.** `glade security status|scan|persistence|permissions`, and read-only MCP tools `glade_security`, `glade_persistence` and `glade_permissions`.

### See where the space went

- **Storage controls.** The active tab is underlined. Choose a cleanup level or sort your apps from a menu.

- **Storage Map.** A new tab in Storage draws the whole disk to scale: every folder is a tile as big as the space it takes. Click to go inside, and use the path above to come back out.
- **What Grew.** Glade now remembers earlier measurements, so it can show which folders got bigger since, and by how much.
- **Unused 1 yr+.** Big folders where nothing has changed for a year, biggest first.
- **System Data, explained.** How much space macOS can free by itself, and the local snapshots it is keeping.
- **Protect This Folder** is now in the right-click menu of every folder in Storage Map and Disk Usage, beside Move to Trash, Uninstall, Show in Finder and Copy Path.

### Duplicates and photos that look alike

- **Choose which copy stays.** Duplicate files are shown side by side with where each one is, its size and date. Glade marks the one it would keep; Click a picture or file row to select it. **Keep This** swaps the copy that stays, and Glade remembers your choice with the scan.
- **Similar Photos, Bursts and Old Screenshots.** A Deep Scan now finds pictures that look almost the same, runs of shots taken seconds apart, and screenshots older than 90 days, with thumbnails so you can compare them. Nothing is ticked for you, and what you remove goes to the Trash.
- **Smaller duplicate pictures count.** Identical pictures of 100 KB or more are now found; other files still need to be 1 MB or more.
- **Scan Photos Library (optional).** Press it and allow access, and Glade compares the photos in your Photos library on this Mac. Deleting is done by Photos, which asks you first and keeps them in Recently Deleted for 30 days.

### Apps & Extensions

- **Reset App.** Move an app's settings, caches and data to the Trash and keep the app, for when one misbehaves. Put Back undoes it.
- **Updates.** See which apps have a newer version. For apps installed with Homebrew, copy the command to update; Glade never installs anything itself.
- **Leftovers** from apps you removed, in one list.
- **Extensions.** Safari and app extensions, Quick Look, Spotlight and audio plug-ins, preference panes, screen savers and editor extensions, with whether each is switched on. Plug-ins in your own Library can go to the Trash from here.

### A better Quick Open

- **Find anything, faster.** Quick Open (`⌘K`) now groups what it finds into Sections, Quick Actions, Maintenance, Running Apps, Storage Findings, Conversations and History, with an icon for each kind, the size, memory or date on the right, and the letters you typed picked out in every result.
- **Narrow it down.** Pills under the search field show only Actions, Storage, Apps, Chats or History; press `Tab` to move between them. A count shows how many things match.
- **More to run from the keyboard.** Flush DNS Cache, Diagnose This Mac, Empty Trash, Thin Local Snapshots, Check Disk Health, Connected Devices and Open Maintenance are all in Quick Open.

### Maintenance and Mac Diagnosis

- **Performance › Maintenance.** One place for upkeep: a Mac Diagnosis that says what is slowing the Mac down right now, and a card for each job with what it found, when it last ran and a single button. Restart macOS helpers that have grown far past their usual size, flush the DNS cache, see the folders Spotlight keeps re-reading, thin local snapshots and empty the Trash. Nothing needs your password, and the two that can't be taken back ask first.
- **From the command line.** `glade maintenance` lists the jobs; `flush-dns`, `restart-helpers`, `thin-snapshots` and `empty-trash` carry them out, the last three only with `--confirm`, alongside `glade usage --grew` and `--unused`, `glade photos`, `glade extensions` and `glade updates`. The MCP scan takes `deep`.

### Disk health and connected devices

- **Is the disk healthy?** Overview shows what the startup disk reports about itself beside its name, and Maintenance has the detail: life used, spare capacity, temperature and hours powered on. `glade disk-health` prints the same.
- **Connected Devices.** Battery now shows the charge of your mouse, keyboard, trackpad and earbuds, with each earbud and the case where they report it. `glade devices` lists them.

### A more useful menu bar window

- **More at a glance.** Disk health beside free space, how fast the network is moving, the battery's health and cycle count, and the charge of connected devices.
- **Quick actions.** Free Up Memory, Empty Trash with its size (it asks first) and Eject for external disks.

### Shortcuts and scheduled scans

- **Your own keys.** Settings › General › Shortcuts changes the keys for Quick Open and both scans, warns when two clash, and can set one that opens Glade from any app. That one is off until you choose it and needs no Accessibility permission.
- **Scheduled scan.** Settings › Alerts can look for things to clear every week or month and tell you only when it finds at least the amount you set. It only looks; nothing is removed.

## 0.7.0 — 2026-12-15

### A redesigned, faster window

- **New dark and light interface.** Glade's main window has been rebuilt from the ground up with crisp surfaces, 1px borders, tabular numbers, custom menus, live Settings search, and warm charcoal dark and porcelain light themes that follow System appearance automatically.
- **Collapsible sidebar (`⌥⌘S`).** Collapse the sidebar into a 56px icon rail or keep it expanded with integrated Assistant conversations, quick bulk conversation cleanup (`Delete Chats Below…` / `Delete Other Chats…`), and a hoverable storage breakdown meter.
- **Instant navigation and lower memory use.** Switching sections, toggling the sidebar or inspector (`⌥⌘I`), and ticking Storage items now respond immediately, with incremental state updates and lazy-loaded modals cutting window memory use dramatically.
- **Focused sub-tabs.** Battery and Network now group their detail panels cleanly (`Overview | Power | Awake & Sleep` and `Overview | Devices | Data Used | Little Snitch`), and Performance puts app filters and search directly in the Apps & Simulators header.

### Clearer Macintosh HD breakdown

- **Far less mystery space.** Overview's storage bar now breaks out **Installed Apps**, **macOS & System**, and **Home & App Data** alongside reclaimable categories instead of lumping hundreds of gigabytes into "Everything Else".

### Faster scans and monitoring

- **Quicker scans, disk walks and cleaning.** Storage scanners, whole-disk usage walks, protection checks, and clean planning now use bulk directory reads, parallel phases, and cached installed-app lookups, while live network traffic uses lighter process-to-app grouping.

### Fixed

- Suppressed the stray browser Reload item on right-click and aligned sidebar icon buttons cleanly.
- Kept Free Up Memory's action buttons visible above the fold without repeating size text in row subtitles.
- Fixed Settings › General preview cards so they reflect your chosen accent colour.

## 0.6.0 — 2026-12-13

### One sidebar, Quick Open and an instant interface

- **One unified sidebar.** Assistant conversations now live directly under the seven sections in a single sidebar, with pinned chats on top, an inline storage meter at the foot, and **Show all…** to jump into older threads.
- **Quick Open (`⌘K`).** Press `⌘K` (or click **Search** at the top of the sidebar) to jump to any section, action, running app, storage item, conversation or past receipt from the keyboard.
- **Folded inspectors on normal and wide screens.** Storage's item details and the Assistant's Sent log now sit cleanly inside the window frame beside your list instead of sliding out as separate drawers, falling back to the toolbar button only when the window is narrow. Wide displays also arrange Overview, Performance, Battery, Network and History into balanced multi-column layouts.
- **Instant switching and smooth resizing.** Visited sections stay ready in memory without re-laying out on every animation frame, making tab switches, sidebar toggles and window resizing feel immediate.

### Faster scans that find far more

- **Twice as fast.** Storage scans and whole-disk usage checks now read folder metadata in bulk, cutting scan and disk-usage times roughly in half while skipping cloud placeholders and staying strictly on your startup disk.
- **More real reclaimable space.** Glade now spots custom Xcode DerivedData and LLVM CAS stores, old `.xcarchive` bundles, Android Studio, Gradle, Xcode device support, Electron, Playwright and simulator caches, plus installed Steam games with their real last-played dates and Workshop folders.
- **System temporary build-up called out clearly.** Large leftover folders in `/tmp` and macOS updater staging copies are reported so you know where missing space went, without ever being selected for deletion.

### Assistant

- **Copy, edit and manage conversations easily.** User messages now support copying and editing mid-thread (rewinding from that turn and resending), and answers have clearer hover actions with tooltips.
- **Mark unread and clear old chats in one step.** Right-click any chat to mark it unread, delete chats below it, delete other unpinned chats, or right-click **Conversations** to clear all unpinned chats at once. The top-left window header now shows the open conversation's name.

### Lower power use and deeper diagnosis

- **Quiet in the background.** Live network and system monitors pause automatically whenever Glade's window is minimised, covered, on another Space or tucked aside in Stage Manager, and active Network monitoring uses half the background CPU.
- **One-shot Mac diagnosis.** Run `glade diagnose` (or `glade_diagnose` and `glade_usage` from an AI coding agent over MCP) for a read-only check of top CPU, GPU and memory drivers, leaking helpers, Spotlight indexing thrash in volatile developer folders, APFS local snapshots, sleep blockers and top storage categories.

### Fixed

- Quitting and reopening multi-process Chromium and Electron apps (such as Aside) now waits for helper processes to finish exiting before relaunching, instead of failing with a LaunchServices miscellaneous error.
- Switching sections no longer leaks dimmed toolbar controls onto other screens or shifts the sidebar under the window controls.

## 0.5.1 — 2026-12-10

- **A new icon.** Glade is now a curious little hedgehog peering through his monocle. He sits on a light background in light mode and a dark one in dark mode, and follows your Mac's icon style.

## 0.5.0 — 2026-11-20

### The Assistant can do what it suggests

- **Approve, and it's done.** When an answer suggests quitting idle apps, shutting down a simulator, a Careful clean, restarting a leaking macOS helper such as the Wi-Fi menu, or a speed test, a card under the answer lists each one with **Approve** and **Not Now**. A clean it ran has **Put Back**, and after a speed test the Assistant tells you what the result means.
- **Choose how much it does by itself.** Settings › Assistant › Actions, also at the bottom of the conversation: **Ask Every Time** (the default) waits for you; **Auto** has a second AI check each action and runs it if that AI approves; **Full Access** runs them straight away.
- **Glade's rules still decide.** Only what Free Up Memory or the clean level would choose, or what you named, ever runs by itself. Personal files, anything permanent and a speed test on a metered connection always wait for you, and the second AI can stop an action but never allow one. In Auto or Full Access, an app you asked to uninstall goes to the Trash without the extra confirmation, one at a time.

### Uninstall any app

- Apps that belong to the system, which includes most from the App Store such as iMovie, Keynote and Xcode, can now be uninstalled from Glade like any other. Glade asks Finder to move the app, and Finder asks for your password or Touch ID; Glade never sees it. The first time, macOS asks whether Glade may control Finder. **Put Back** brings the app back the same way.
- The Assistant can now propose these apps when you name them, ticked like the rest.
- On the command line, `glade uninstall --finder` and `glade undo --finder` do the same.

### Assistant

- **Your conversations are kept.** A column beside the conversation lists earlier ones under Pinned, Today, Yesterday and so on. Open any to read it or carry on, and rename, pin or delete it from its menu. Starting a new conversation no longer loses the last one.
- **Questions go where you meant.** A pasted screenshot's file name no longer turns a question into a clean-up ("CleanShot" isn't "clean"), and a follow-up in a conversation about your network still gets your network's readings.
- **It knows what Glade can do with your router.** The Assistant is told whether your gateway's access code is saved, so it no longer says it can't see it or sends you to the sticker.
- **Effort for each AI.** Choose how hard each AI thinks, and the second opinion too, in Settings › Assistant or under the question box.
- **Signing in to an AI is one click.** An AI that needs signing in, such as Gemini, has **Sign In…**, which opens Terminal running its command, and a button to copy the command. Glade looks again when you come back.
- **Links in answers open.** A web address in an answer can be clicked.

### Performance and Network

- **Unfamiliar names explain themselves.** `swift-frontend` says it's the Swift compiler, `node` says it's JavaScript and which app started it, and macOS helpers that leak, such as the Wi-Fi menu, are marked when they use far more memory than usual.
- **Forget removes your router's access code.** It did nothing when a different copy of Glade had saved the code; now it removes it, or says why it couldn't.
- **Little Snitch's import date and Import Again… sit together** at the top of its card.

### Fixed

- An app you deleted by hand but installed with Homebrew no longer keeps its leftovers hidden from App Leftovers.

## 0.4.1 — 2026-11-17

- **Adding your AT&T gateway's access code works.** Saving the Device Access Code always said "The router didn't answer", even on the router's own network. Glade now signs in and keeps the code in your Keychain, and if the router really is slow to answer, it says so instead of claiming it can't sign in to that router.
- **The Assistant's answers line up with the question box.** Answers start where your typing does, and buttons such as **Save Cleaned Backup…**, **Copy** and **Show What Was Sent** sit on the same edge as the answer's text.

## 0.4.0 — 2026-11-12

### Network

- A new **Network** section answers "is it my Wi-Fi, my internet, or the service?" It draws your connection from this Mac to your router, your provider and the internet, each with its latency, so a slow hop stands out, and leads with a plain verdict such as "Uploads are making everything wait" or "Your Wi-Fi signal is weak here".
- **Latency** updates every second while the section is open, like the ping graph in a call app. **Wi-Fi** shows the signal, band, channel and link rate.
- **Test Speed** runs macOS's own speed test when you ask. It tells you first how much data it will use, then how much slower your line gets when it's busy, and whether that's good enough for calls, 4K and game streaming.
- **Using the Network** lists the apps sending and receiving the most, now and today, and Performance gains a Network column.
- **Data Used** counts what this Mac used today, this week and this month, by day, app and network, while Glade is open.
- To tell your networks apart by name, macOS asks for Location access the first time. Everything else works without it.
- **Settings > Network** turns the section off, changes the host latency is measured against, and sets how long a speed test runs.

### Your router

- On an AT&T gateway, **Your Network** shows whether your internet line is up and lists the devices on your network with their signal, without a password.
- You can add the gateway's Device Access Code. Glade checks it by signing in and keeps it in your Keychain, where no AI ever sees it.

### Little Snitch

- Import a Little Snitch backup on Network, and Glade points out rules that let anything through, duplicates, conflicts, rules for apps you've removed, and ones unused for a year.
- **Review with Assistant** explains what to tidy. **Save Cleaned Backup…** writes your backup without the rules it suggested deleting, ready for Little Snitch's own Restore from Backup, which saves your current rules first. The review also names Little Snitch's filters for doing it by hand.
- Glade only reads the file you choose. It never touches Little Snitch itself.

### The Assistant remembers

- It follows the conversation, so "and the other one?" or "is it safe to quit that?" is answered in the light of what came before. **New Conversation** starts afresh.
- When an answer learns something lasting, such as your internet provider or a problem that keeps coming back, it offers **Remember**. Your notes go with every question after that, and you can change them in **Settings > Assistant**.
- **Settings > Protection > Always clear**: name an app you no longer use, and its leftovers and caches are ticked whenever you clean. Leftovers go to the Trash. Personal files, installed apps and anything that can't come back never are, and unattended cleans leave these rules out.

### Command line and AI agents

- `glade network` says where a slowdown is, with the readings behind it. `glade network watch` follows latency second by second and names what was busiest at each spike. `glade network check www.netflix.com` tells a slow service from a slow connection. Also `glade network usage`, `apps`, `router` and `test`, which says how much data it would use before you confirm.
- `glade littlesnitch` imports, reviews and writes a cleaned backup; `glade notes` and `glade rules` manage what the Assistant remembers and always clears; `glade ask --continue` follows on from your last question.
- Coding agents connected to Glade get the same tools. They see verdicts, numbers and app names, never your network's name, addresses or device names.

## 0.3.0 — 2026-11-12

### Battery

- A new **Battery** section (called Energy on a Mac without a battery) shows the charge with one plain sentence, such as "On battery, about 6½ hours left", and a chart of the last 24 hours, 7 days or 30 days with time on the charger and asleep shaded.
- **Health**, **Power** and **Temperature** each get a panel: how much of its original capacity the battery still holds, how hard the Mac is working, and how warm the battery is.
- **Using the most power** lists apps by the energy they've used now, over the last hour, the last 12 hours or since you unplugged, with Quit on the row. It counts processor work only; the screen and graphics chip aren't split between apps.
- **Keeping your Mac awake** names what is stopping it sleeping and for how long, including tools like `caffeinate` and simulators playing sound, with Quit or Shut Down beside each.
- **While it slept** lists recent sleeps with the charge lost and how often the Mac woke; open one to see why.
- The **charge limit** you set in System Settings is shown, with a shortcut to change it there. macOS doesn't let other apps change it.
- Six alerts in **Settings > Alerts**: charged past the limit, limit turned off and health below 80% are on; hot while charging, kept awake on battery and a large drain while asleep are off until you switch them on.
- **Settings > General > Battery detail**: Simple shows sentences and percentages; Technical adds watts, volts, mAh and cycle counts.
- On battery, the menu bar shows the time left and what is using the most power, and Overview has a Battery tile.
- Ask the Assistant "What's draining my battery?".

### Uninstall apps

- Storage has an **Apps** section: every app with its size, when you last opened it and where it came from, with big and long-unused ones first. Nothing is ever ticked for you.
- Uninstalling moves the app and its own settings, caches and data to the Trash, and **Put Back** returns it all. The inspector shows what goes and what stays, such as data another app shares.
- Apps that come with their own uninstaller (Adobe's, for example) get **Open Uninstaller**, because it removes parts Glade can't reach. Apps macOS asks for your password to remove get **Show in Finder**.
- In **What's on This Disk**, each folder in your Library says which app uses it, or that no installed app does. From a row you can move a folder to the Trash, uninstall an app or find it in Storage.

### Ask the Assistant to remove things

- Ask it to remove apps by name ("remove the Adobe apps", "uninstall iMovie"). It lists what matches with a reason for each, and a second AI notes what to know first: a subscription that keeps billing, files only that app opens, other apps from the same developer.
- Only what you named, and what Glade can remove, starts ticked. **Review and Remove…** opens the usual confirmation; everything goes to the Trash and the card offers **Put Back**.
- For this, the AI you chose is sent the names, sizes and last-opened dates of the matching apps. [PRIVACY.md](PRIVACY.md) has the full list.

### Command line and AI agents

- New commands: `glade battery`, `glade energy`, `glade awake`, `glade sleeps`, `glade installed` and `glade uninstall` (a dry run unless you add `--confirm`), with matching tools for agents connected to Glade.
- `glade ask` lists what it proposes removing and prints the commands to do it. It never removes anything itself.
- `glade show <section> --background` changes the window's section without bringing Glade in front of what you're doing.

### Fixed

- In the menu bar, a suggestion's warning ("May be in use by Bitrig") and the memory reading ("Under pressure") are no longer cut off.
- In dark mode, cards stand out from the window again instead of blending into it.

### Changed

- With Battery in the sidebar, Assistant is ⌘5 and History is ⌘6.

## 0.2.3 — 2026-11-12

### Fixed

- In Storage, the group headings (Simulators, Agent Worktrees and so on) scroll along with their items. Before, the top one stuck to the window on a lighter strip with a gap beneath it, which stood out in dark mode.
- Searching Storage for something that isn't there shows "No Results" across the whole list, with the Free Up bar at the bottom where it belongs, instead of a lighter band and the bar floating halfway up.

## 0.2.2 — 2026-11-12

### See what "Other" is

- On Overview, **Other** now opens a list of everything else on the disk, biggest first: your home folder, apps, macOS and the simulator systems and assets it downloads, system data and memory swap. Open any folder to see the biggest things inside it, and how much of it Storage already lists. It reads names and sizes only, and protected folders are never measured. `glade usage` shows the same from the command line.
- Other sits with the rest of the key under the storage bar instead of on the heading's line.

### Storage

- An older version of a test browser is cleared after three days once a newer version beside it is the one being used, instead of waiting a month.
- Hidden Xcode build folders inside projects (`.deriveddata` and the like, which scripts and agents make) are found and cleared like any other build data.
- Aside's saved sessions older than two weeks are listed, and CleanShot's capture history is listed once it is a week old instead of a month. Both are yours to decide: Glade never ticks them, and they go to the Trash.
- Free just the rows you highlight: Shift- or Command-click several, then right-click and choose **Free Up…** (or press Delete). What you ticked elsewhere stays as it was.

### Fixed

- Pointing at the storage bar on Overview shows the slice under the pointer. Before, every part of the bar answered as Other.
- The key under the bar no longer flickers as the pointer moves from one entry to the next.

## 0.2.1 — 2026-11-11

### Fixed

- Glade now notices Full Disk Access on newer versions of macOS. Before, it could go on saying access was off after you had switched it on.

### More space from Balanced

- Each test and preview simulator Xcode makes is now its own item ("Test simulator · iPhone 17 · iOS 27.2"), with its own size and last use. One clone Xcode used today no longer holds back the ones it hasn't touched for days, and a simulator that's running is always left alone.
- Build folders inside your projects and their worktrees (`build`, `dist`, `.build`, `DerivedData`, `target` and the like) are cleared sooner, because the next build makes them again: Balanced takes them after 3 days without work on the project, Careful after a week. Installed packages such as `node_modules`, worktrees and agent history still wait 14 days.
- Each downloaded version of a test browser (Playwright, Puppeteer, Cypress) is its own item, so versions you stopped using months ago go even when you ran a newer one today.
- When a bolder level would free a lot more, the low-space alert says so, as do `glade plan` and `glade doctor`: "Balanced frees 33.3 GB. Aggressive would free 143 GB, including Xcode build data (54.7 GB) and simulators (28.1 GB)."

### Free Up Memory

- One button to lighten the load, the way Free Up does for storage. On Performance (⌘Return), on Overview and from the menu bar, Free Up Memory shows every app it would quit and simulator it would shut down, with how long each has sat idle and the memory it holds, and asks "Quit 2 apps and shut down 2 simulators?". It ticks only the ones it's sure nobody is using; anything with a doubt ("May be in use by Bitrig"), anything you used in the last few minutes and anything that goes with a game or full-screen video in front starts unticked. What's in front, playing or recording sound, keeping the Mac awake or on your keep-running list is never on it, and it says what it's leaving alone ("Leaving Safari, Xcode and Music: in use").
- Apps are asked to quit, never forced, so one with unsaved work can ask you first; the result says so ("Still open: it may be asking about unsaved changes") and shows memory in use before and after, as measured.
- The memory pressure alert says how much Free Up Memory would give back, and clicking it opens the list.
- Big apps left unused for half an hour or more are suggested even when they do a little in the background, as a browser with open tabs does, and menu bar apps or moving wallpapers keeping the graphics chip busy are named as such, with Quit offered when nobody has used them for a while.
- `glade relieve` does the same from the command line and for AI agents: a dry run by default, `--confirm` to do it.

### Storage

- Bitrig's own simulators are listed with their size under Everything, marked as managed by Bitrig. Glade never selects or removes them.

### Quicker

- Storage and Performance open straight away when you switch to them, even with hundreds of items found and dozens of apps running. Overview, the clean bar and the menu bar also add up your selection once instead of every time they're drawn.
- Click Memory, Processor or Graphics on Overview to open Performance with its apps sorted by that reading.

## 0.2.0 — 2026-11-11

### Honest about the Trash

- Glade now says "freed" only for space that is free straight away. Things it moves to the Trash still take up space until you empty the Trash, so they're counted on their own everywhere: "102 GB ready to free · 12 GB to the Trash" on Overview and in Storage, and a clean that only moves things to the Trash asks "Move 18 items to the Trash?" and ends with "Moved 110 GB to the Trash. Space is freed when the Trash is emptied."
- The confirmation lists every item with whole rows and a count, says up front how many can't be recreated, and its button says what will happen: "Free Up 102 GB" or "Move to Trash". The result shows free space before and after only as measured, warns when something was left in place, and says "Put back 18 items" once you've put them back.
- After a clean that moved things to the Trash, Show Trash opens it in Finder. Putting things back says plainly when only some came back ("Put back 9 of 11 items") or none did.
- The setting that sends things to the Trash is now called "Use the Trash where possible": simulators and worktrees are always removed by Xcode's and git's own tools.
- When only some of the items removed straight away can't be recreated, the confirmation says the rest rebuild or download again and names the exceptions ("Can't be recreated: Archive – Lantern 2.3"), or counts them when there are more than three. Long names wrap instead of being cut short.
- The clean levels say what they actually select: Careful takes things that rebuild themselves and haven't been used lately, Balanced adds old downloads, idle simulators and stale agent history, and Aggressive adds tools you'd reinstall and things used recently.
- History keeps freed and moved-to-the-Trash apart in its total and in each clean, and groups a clean's items as "In the Trash", "Deleted" and "Left in place".
- A folder inside another selected folder is counted once, and cleaned with it, so the number of items agrees from Storage to the result.

### Look and feel

- The accent colour you choose now colours the sidebar too.
- The assistant's answers are shown with their formatting: bold, lists, small headings, code and tables, each labelled with the AI (and model, if you picked one) that wrote it. You can choose the model right in the chat.
- The assistant's advice on Storage sits on the list's own grid, and its reasons always include something to review when there is one. Ask keeps its size while it works.
- Pointing at Overview's storage bar shows each slice's name and size, and the key separates what Glade can clear from everything else on the disk.
- Performance has one status style that agrees with each chart's colour, quieter empty cells, and a table that ends on a whole row; power and uptime sit under the title.
- History rows highlight under the pointer and when chosen. The scan shows what it has checked and how much it has found so far.
- Overview, Performance and History sit in the middle of a wide window, and History's rows are narrower so each size is near its name.
- Click the advice's counts on Storage ("3 to review") to see which items they are and why; choosing one shows its row. The advice text keeps a comfortable line length, and the clean level now sits beside Free Up.
- Performance hides the Graphics and Last Used columns when nothing in them has a reading, and its search field is narrower.
- Settings uses shorter labels ("Ask AI at alert thresholds", "Daily limit", "Search file contents") and the same effort choices as the chat.
- Simulators are named one way everywhere: "iPad Air 11-inch · iOS 27.2".
- The chat's AI, model and effort menus open above the question box instead of over it, and every answer names its AI and model the same way.
- The second opinion's AI and model sit together in one row of Settings, apart from each AI's everyday model. Setup and Settings use the same names ("Open at login", "Command line tool").
- Overview's cards share one inner margin, and the storage key keeps one four-column layout at every window size.
- The advice counts' lists show each item's size, and refused suggestions read "1 suggestion refused".
- Checkboxes and the main button turn grey when Glade's window isn't the active one, like the rest of macOS. Warning colours sit on symbols, so the words beside them stay easy to read.
- The Glade menu has Check for Updates… in an installed copy (0.1.0 left it out) and a new Open at Login item.
- Calmer details throughout: plain recovery words ("Downloads again", "Needs reinstall", "Can't be undone"), one figure style, a shorter search prompt, wider inspectors, and tidier Settings, Setup and menu bar wording.

### Storage

- Some things that live in cache folders aren't caches, and Glade now treats them that way: Poetry's project environments, the local storage of Deno programs and R's renv packages are left alone; models downloaded with llama.cpp or Buzz count as AI models; Yarn's Plug'n'Play packages and the browsers Playwright, Puppeteer and Cypress run say they need reinstalling and wait for a bolder level; and the Maven repository is flagged because it can hold your own `mvn install` builds.
- JetBrains caches wait for Balanced, since reindexing a project takes a while.
- Finds tool versions installed with mise, Bundler's and RubyGems' download caches, and the installer downloads pyenv and rbenv keep.
- Finds old Claude Code and Cursor Agent versions those tools keep after updating themselves, often hundreds of megabytes each. The version the command runs, a newer one waiting to switch over and the one before it always stay, and nothing is offered while an older version is still running.

### Safety

- Caches of Chromium-based apps such as Slack, Discord, VS Code and Docker Desktop are left alone while that app is open, even when they haven't changed for days, and a toolkit or runtime that a running program was started from is never removed. Both are checked again at the moment of removal.
- Codex's synced plugins, bundled marketplace and backups, and Antigravity's knowledge, skills and conversations, are no longer mistaken for scratch files. Gemini CLI's own skills, agents, commands and hooks are protected like other agents' memory, and Codex's tool runtimes aren't offered while Codex is running.
- Endpoint security, VPN and device management software (CrowdStrike, SentinelOne, ESET, Jamf, GlobalProtect, Cisco Secure Client and others) is now a protected area: removing its files can set off tamper alarms your organisation sees.

## 0.1.0 — 2026-11-11

The first version of Glade. It shows what is using your Mac's storage, memory, processors and graphics, and clears it safely.

### Storage

- A scan finds what can be cleared across 26 categories: app and browser caches, logs, Xcode build data, simulators and their runtimes, package caches, project dependencies and build output, toolkits, AI models, agent history and leftover worktrees, editor extensions, leftovers of removed apps, old installers, large and long-unused files, and more.
- Scan Including Duplicates also finds identical files in your own folders.
- Every finding says how it comes back: it rebuilds itself, downloads again, needs a reinstall, or is permanent.
- Three levels choose what to clear: Careful, Balanced and Aggressive. Change any choice by hand before you clean.

### Search

- Optional and off by default: Glade can read what documents, PDFs and images contain, on this Mac only, so you can search by meaning (`glade search "the lease for the flat"`), find files like another, and find near-identical photos and documents.

### Safety

- Keys and credentials, Keychains and password managers, your AI agents' memory and settings, Photos and other libraries, Messages, Mail, Notes, iCloud Drive and other synced folders, browser profiles, backups and `.git` folders are never scanned, shown or removed. Add folders of your own.
- Only things a scan found can be removed, and every path is checked again at the moment of removal.
- Personal files are never chosen for you.
- Things that rebuild are deleted; everything else goes to the Trash and can be put back.
- Caches aren't offered while their app is open, and worktrees with uncommitted changes are never removed.

### Performance

- Live processor, memory, graphics, disk and thermal readings, and every app with its helpers grouped and what it is doing.
- Suggestions for what to quit, which leave alone the app in front, anything playing or recording, and anything keeping the Mac awake.
- Quit an app politely, or shut down idle simulators with their apps and data kept.
- Alerts when free space runs low, memory is under pressure or the processor stays busy.

### Your AI

- Ask a question about your Mac, or have your AI refine a clean towards a goal such as "free 30 GB".
- Works with Claude Code, Codex, OpenCode and Apple Intelligence. Gemini CLI, Cursor CLI, GitHub Copilot CLI, Qwen Code and Ollama are supported from their documentation and not yet tested.
- The AI gets no tools and never sees what's inside your files. Glade drops any suggestion that breaks its rules, and keeps a record of what was asked and answered.

### For coding agents

- The `glade` command line does everything the app does, with JSON output and nothing removed without `--confirm`.
- `glade guide` briefs Claude Code, Codex, Cursor and other agents on the safety rules and the commands.
- `glade mcp` runs Glade as an MCP server.

### Good to know

- Glade needs macOS 26 or later. Give it Full Disk Access to measure everything.
- It checks for updates once a day and installs an update the next time it quits. This can be turned off.
- There is no account, analytics or server. Report a Problem saves a report to your Desktop for you to attach to an issue.
