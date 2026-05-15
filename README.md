# TVViewer

A macOS app for viewing and controlling an Apple TV from your Mac. TVViewer displays the Apple TV screen via AVFoundation capture and provides a virtual remote — either driving the tvOS Simulator or a real Apple TV through an external command bridge.

It also ships a built-in MCP server (`TVViewerMCP`) so AI coding assistants like Claude Code can see the screen and press remote buttons.

## Requirements

- macOS 14.0+
- Xcode 16+ (or the Swift 5.9 toolchain)
- [pyatv](https://github.com/postlund/pyatv) (for controlling a real Apple TV)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (only if regenerating the `.xcodeproj`)

## Build

Build and package the app using the included script:

```bash
Scripts/package_app.sh debug
```

For a release build:

```bash
Scripts/package_app.sh release
```

Then launch:

```bash
open TVViewer.app
```

The first capture start may prompt for camera permission. macOS exposes the Apple TV screen input through AVFoundation's video capture APIs.

### Regenerating the Xcode project

If you modify `project.yml`, regenerate with:

```bash
xcodegen generate
```

## MCP Server

TVViewer includes an MCP (Model Context Protocol) server that lets AI assistants observe and control the Apple TV. After launching `TVViewer.app`, configure your MCP client to use the bundled helper:

```json
{
  "mcpServers": {
    "tvviewer": {
      "command": "/path/to/TVViewer.app/Contents/MacOS/TVViewerMCP"
    }
  }
}
```

### Available tools

| Tool | Description |
|------|-------------|
| `tvviewer_status` | Return capture, remote, and control server status |
| `tvviewer_press` | Press one Apple TV remote button |
| `tvviewer_sequence` | Press multiple remote buttons in order |
| `tvviewer_screenshot` | Return the current Apple TV frame as PNG |
| `tvviewer_capture_devices` | List available video capture sources |
| `tvviewer_select_capture` | Select a capture device by ID |

The server communicates over stdin/stdout using JSON-RPC. Set `TVVIEWER_URL` to override the default control server address (`http://127.0.0.1:8976`).

## Remote Backends

TVViewer supports two remote control backends, configurable in the app's settings:

**Simulator** sends Accessibility keyboard events to drive the tvOS Simulator.

**External Command** is a real-device adapter. Set an executable and argument template in the app. The template receives `{button}` and can point at [pyatv](https://github.com/postlund/pyatv), a custom bridge, or any other Apple TV control tool.

Example template:

```
{button}
```

## Project Structure

```
TVViewer/
├── App/              # App entry point and entitlements
├── Models/           # Data types (RemoteButton, AppStatus, etc.)
├── ViewModels/       # CaptureViewModel, AppViewModel, AppleTVBridge
├── Views/            # SwiftUI views (ContentView, remote, capture, settings)
├── Services/         # SimulatorManager, RemoteController, HTTP server
├── Resource/         # Asset catalog
TVViewerMCP/          # Standalone MCP server binary
Scripts/              # Build and packaging scripts
```

## License

[MIT](LICENSE)
