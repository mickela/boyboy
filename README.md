# Boyboy

A native macOS local AI workspace, developer playground, and Ollama client built with **Swift 6**, **SwiftUI**, and **SwiftData (SQLite)**.

## Features
- **Multi-Conversation Projects**: Organize conversations inside projects with relative timestamps and instant search.
- **SQLite Persistence**: All projects, conversations, branched messages, presets, automations, and API request logs are stored locally in `~/Library/Application Support/Boyboy/boyboy.sqlite`.
- **Streaming Chat & Branching**: Progressive streaming from Ollama, reasoning/thinking blocks, syntax-styled code blocks with one-click copy, edit & resend, regenerate, and branch switching.
- **Developer Playground**: Collapsible right inspector (`⌘⌥I`) for model parameters (temperature, top-p, top-k, context length, repeat penalty, seed, keep-alive, JSON mode), system prompt presets, live API JSON & tok/s inspector, and side-by-side **Compare Mode**.
- **Automations**: Schedule recurring prompts against local Ollama models (interval or daily schedules), run on demand, and inspect every run as a saved conversation.
- **Model Manager**: Discover installed models, inspect loaded VRAM/RAM models (`/api/ps`), pull new models with live progress, and delete models.

## Running
```bash
# Build & package Boyboy.app
chmod +x scripts/build-app.sh
./scripts/build-app.sh

# Launch the app
open build/Boyboy.app
```

You can also open `Package.swift` directly in Xcode (`open Package.swift`) to run or preview.
