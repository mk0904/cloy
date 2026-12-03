# Cloy

Native macOS open-source Cluely alternative powered by the **Groq API**, built in Swift with stealth mode enabled by default.

## Stealth & Fail-Safe Guarantees
- **No Dock icon** (`LSUIElement = true` + `NSApp.setActivationPolicy(.accessory)`)
- **No Menu Bar / Status Bar icon**
- **Invisible to screen sharing & recording** (`NSWindow.sharingType = .none` — hidden from Zoom, Google Meet, Teams, OBS, QuickTime, and ScreenCaptureKit)
- **Non-activating floating panel** (`NSPanel` `.nonactivatingPanel` + `.ignoresCycle` — stays out of `Cmd+Tab` and doesn't steal focus)
- **Zero OS popups on failure** — network, API, audio, or permission errors are shown only as subtle inline notices inside the overlay or logged to `~/Library/Application Support/Cloy/cloy.log`

## Global Hotkeys
| Shortcut | Action |
|---|---|
| `⌘ \` | Toggle overlay visibility |
| `⌘ ⇧ S` | Capture screen & solve with Groq Vision |
| `⌘ ⇧ A` | Record microphone & answer via Groq Whisper + LLM |
| `⌘ ⇧ C` | Ask Groq about current clipboard text |
| `⌘ ⇧ X` | Clear conversation & panic-hide |
| `⌘ ⌥ Arrows` | Nudge overlay position |
| `⌘ ⇧ Q` | Quit Cloy |

## Build & Run
```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open build/Cloy.app
```

You can set your Groq API key in the in-app Settings (`⚙`) or via `GROQ_API_KEY` in your environment.
