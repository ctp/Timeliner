# Timeliner

A native macOS document-based app for visualizing events on a horizontal timeline. Built with SwiftUI and SwiftData.

Timeliner is a **viewer**: the app displays timelines and can't edit them, so nothing gets changed by accident. Timelines are created and edited with the `timeliner` command-line tool, which comes with the app and is ideal for AI agents such as Claude Code.

## Features

- **Document-based** — Each timeline is saved as a `.timeliner` file that you can create, open, and share
- **Flexible dates** — Events support year, month, day, or hour/minute precision, so you can mix "1776" with "June 15, 2024 at 3:00 PM" on the same timeline
- **Point and span events** — Represent moments as dots or durations as bars
- **Lanes** — Organize events into horizontal tracks with custom names and colors
- **Eras** — Mark date ranges as named background bands that span all lanes (e.g. "Q1", "Vacation")
- **Pan and zoom** — Drag or scroll horizontally to pan; pinch to zoom. Fit-to-content with **Cmd+0**
- **Adaptive time axis** — Tick labels adjust from hours to decades depending on zoom level
- **Inspector panel** — View the details of an event, lane or era in a side panel (**Cmd+I**); opens when you select a lane or era
- **Point event labels** — Toggle labels on point events with **Cmd+L**; labels auto-stagger to avoid overlaps
- **Connection lines** — Git-style railroad-track lines connect events within a lane
- **Today line** — A vertical accent-colored line marks the current date on the timeline (toggle via **View > Show Today Line**)
- **Export** — Export the timeline as a PDF or PNG via **File > Export** (**Shift+Cmd+P** / **Shift+Cmd+G**)
- **Command-line tool** — Create, query and edit documents with `timeliner`, whether or not they're open
- **AppleScript** — Standard document commands (open, close, save, and so on)

## Usage

### Creating and editing data

Events, lanes, and eras are created and modified with the `timeliner` command-line tool. This makes Timeliner well-suited for AI-driven workflows where an assistant (e.g. Claude Code) populates timelines programmatically.

The app itself doesn't edit. If a document is open when the tool changes it, its window updates right away, and **Edit > Undo** reverses the change.

### Navigating

- **Drag** the time axis to pan
- **Scroll horizontally** (trackpad or scroll wheel) anywhere to pan
- **Pinch** on the time axis to zoom
- **Cmd+0** to fit all events in view

### Viewing details

- **Click** an event, or a lane or era in the sidebar, to select it
- **Cmd+I** to open the inspector and view event details
- **Hover** over an event to see its title in a tooltip

Events without a lane appear in an "Unassigned" section at the bottom.

### Exporting

Use **File > Export > Export as PDF…** (**Shift+Cmd+P**) or **Export as PNG…** (**Shift+Cmd+G**) to save the full timeline as a static image. The export matches the current viewport zoom level and always includes point event labels. The color scheme (light or dark) matches the app's current appearance.

### Command line

The `timeliner` tool is the way to edit timeline data. It comes inside the app and works whether or not a document is open.

**With an AI agent**, such as Claude Code: choose **Help > Using Timeliner from the Command Line**, click **Copy Instructions for Agent**, and paste them to your agent along with what you'd like ("make a timeline of the Apollo missions"). Or tell it yourself:

> Use Timeliner's command-line tool to create and edit my timelines. Before you start, read its instructions by running: /Applications/Timeliner.app/Contents/Helpers/timeliner --help
>
> If you run commands in a sandbox, ask me to approve running this tool outside it. It needs macOS services that sandboxes often block. If you can't do that, give me the commands to run in Terminal.

Some agents run commands in a sandbox that blocks the macOS services `timeliner` uses to edit documents safely. The tool then stops with an error and changes nothing. What you can do depends on the agent:

- **If it can ask to run commands outside the sandbox**, as Codex can, approve the request. If it can allow specific commands, you can allow just `timeliner`.
- **If it can't**, it can't edit timelines itself. The ChatGPT app has been reported to work this way. Use a different agent, or ask it for the commands and run them in Terminal.

**In Terminal:** choose **Timeliner > Install Command Line Tool…** so you can type `timeliner` instead of the full path. Then:

```bash
timeliner doc new Work.timeliner
timeliner lane add --doc Work.timeliner --name Work --color "#3498DB"
timeliner event add --doc Work.timeliner --title "Project Kickoff" --start 2024-06-01 --lane Work
timeliner doc open Work.timeliner
```

`timeliner --help` explains the rest: how documents are chosen, when changes are saved, and how to make many edits at once. `timeliner help event add`, for example, covers a single command.

### AppleScript

Timeliner supports the standard document commands: `open`, `close`, `save`, `make new document`, `count`, `exists` and `quit`. Lanes, events and eras aren't scriptable; use the command-line tool.

## Building

Requires Xcode and macOS. Open the project in Xcode and build, or from the command line:

```bash
xcodebuild build -scheme Timeliner -destination 'platform=macOS'
```

### Running tests

```bash
xcodebuild test -scheme Timeliner -destination 'platform=macOS' -only-testing:TimelinerTests

# Command-line tool and AppleScript, end to end (quit Timeliner first)
scripts/test-cli.sh path/to/Timeliner.app
```

## Technical Overview

### Stack

- **Swift 6** with strict concurrency
- **SwiftUI** for the entire UI layer
- **SwiftData** for persistence via `DocumentGroup`
- **Swift Testing** for unit tests

### Data model

| Model | Role |
|-------|------|
| `FlexibleDate` | Variable-precision date (year through minute) with timezone-aware storage |
| `TimelineEvent` | Title, description, start/end `FlexibleDate`, and lane |
| `Lane` | Named horizontal track with color and sort order |
| `Era` | Named date range rendered as a background band across all lanes |

`FlexibleDate` is stored as JSON-encoded `Data` inside `TimelineEvent` and `Era` since SwiftData doesn't natively support custom value types. Day-precision and coarser dates store raw calendar values; time-precision dates store UTC internally and convert to local time for display.

### Document format

`.timeliner` files are document packages:

```
MyTimeline.timeliner/
  StoreContent      # SwiftData SQLite database
```

There is one supported format. Documents created before eras were added are not supported.

### Coordinate system

`TimelineViewport` maps between dates and screen x-positions:

- `centerDate` — the date at the center of the viewport
- `scale` — seconds per point (higher values = more zoomed out)
- `xPosition(for:)` / `date(forX:)` — bidirectional conversion

### Layout

Events within a lane are packed into sub-rows using an interval-collision algorithm (`TimelineLayoutEngine`). Point events always go in row 0; spans are placed in the first sub-row without overlap. Lanes expand vertically to fit. Point event labels use a tiered stagger layout (up to 4 tiers above, 2 below) with a second pass to offset labels away from crossing connector lines. Layout constants are centralized in `TimelineConstants`.
