# MemStats

MemStats is a lightweight macOS app that shows how much physical memory each running application is using. It refreshes automatically and can share the latest snapshot with a desktop widget.

## Features

- Lists running apps sorted by physical memory footprint
- Groups related processes (same bundle, helper apps, and name satellites)
- Refreshes every 10 seconds in the background
- Manual refresh from the main window
- WidgetKit extension (small, medium, and large) via App Group
- Standard macOS window with system traffic-light controls (zoom button disabled)

## Requirements

- macOS 26.3 or later
- Xcode 26.5 or later

## Build and run

From the project root:

```bash
./run.sh
```

Or build in Xcode by opening `MemStats.xcodeproj` and running the **MemStats** scheme.

The helper script builds a Debug app to `./build` and launches it.

## Widget

1. Build and run the main app at least once so it can write a snapshot to the shared App Group.
2. Add the **MemStats** widget from Notification Center.
3. The widget reads the latest snapshot saved by the app. Open the app again if the widget shows the placeholder message.

## Project layout

| Path | Description |
|------|-------------|
| `MemStats/` | Main SwiftUI app |
| `MemStatsWidget/` | WidgetKit extension |
| `Shared/` | App Group snapshot store shared by app and widget |
| `run.sh` | Build and launch script |

## Privacy and permissions

MemStats reads process information via `/bin/ps` and memory footprint via `proc_pid_rusage`. App Sandbox is disabled for the main app so it can access system process data. The widget extension uses the App Group `group.com.jiahang.MemStats` to read snapshots written by the app.

## License

See repository license if provided.
