# Contributing to Maclings

Thanks for wanting to help two pets do nothing useful. Bug reports, fixes, new tricks and new pets are all welcome. For anything big, please open an issue first so we can agree on the direction before you spend a weekend on it.

## Build and run

You need an Apple Silicon Mac with macOS 14 or later and Xcode 15.3 or newer (Swift 5.10). The project is a plain SwiftPM package, and its only dependency is Sparkle.

```bash
swift build                                  # compile

# bundle a debug build into build/Maclings.app and run it with throwaway data
MACLINGS_CONFIG=debug scripts/build.sh
MACLINGS_DATA_DIR=/tmp/maclings-test build/Maclings.app/Contents/MacOS/Maclings
```

Plain `scripts/build.sh` makes a release build in the same place, so check which one you built last before you run it.

If you build inside a restricted sandbox (some AI coding assistants use one), add `--disable-sandbox` to `swift build`, and run the app and the scripts outside that sandbox.

### Debug and release are different apps

| | Debug | Release |
|---|---|---|
| Debug menus (make a pet do something right now) | yes | not compiled in |
| `MACLINGS_*` environment variables | work | ignored |
| Where memories are saved | `MACLINGS_DATA_DIR` if you set it | always `~/Library/Application Support/Maclings/` |

**Please test with a debug build.** A release build ignores `MACLINGS_DATA_DIR` and writes to the real data folder. If you have pets of your own, that folder is their whole life story, so don't delete it or test on top of it.

`scripts/install.sh` quits the running app and replaces the copy in `/Applications`. You don't need it to contribute.

## Before you open a pull request

`scripts/verify.sh` is the standard check. It compiles both configurations, renders a pile of snapshots, runs the self-tests and compares everything byte for byte with a baseline on your machine.

```bash
scripts/verify.sh --baseline     # once, on a clean checkout, before you change anything
scripts/verify.sh                # after your change (--quick skips the slowest step)
```

If you only moved code around, everything should match. If you changed how a pet looks, some snapshots will differ, and that's fine: look at them in `build/verify/snap/`, make sure the differences are the ones you wanted, and mention them in the pull request. A before and after picture helps a lot.

If you touched debug code, menus or environment variables, also run `scripts/build.sh` and then `scripts/check-release.sh build/Maclings.app`. It checks that no debug text ended up in the release binary.

Dragging, clicking and petting can only be tested by hand. Tell us what you tried and what you didn't.

## The rules that matter most

The full list is in [AGENTS.md](AGENTS.md) (in Chinese). It applies to people and AI assistants alike. The short version:

- **Behaviour and looks are separate.** The brain only produces a `PetPose`, and a renderer only reads it. Renderers don't change state, and behaviours don't check which species they're running on.
- **Three languages, always.** Any text a user can see is written as `L("中文", "English", "日本語")`. If you're not confident in one of them, write your best guess and say so in the pull request.
- **Debug features live inside `#if DEBUG`.** Not behind a runtime check. Files that exist only for debugging go in `Sources/Maclings/Debug/` and are wrapped entirely.
- **Nobody gives the pets orders.** Feeding, bathing and reading the diary are fine. A menu item that makes a pet dance on command is not, unless it's debug only. What they do should come from their personality and from living with you.
- **Some names are frozen.** Species ids, gesture names, behaviour keys, milestone keys and `UserDefaults` keys are saved on people's Macs. Renaming one breaks their pets' memories. This is why Clawd's species id is still `claude`.
- **Don't edit generated files by hand.** `ClawdSprites.swift`, `MenuBarIconFrames.swift` and `Website/site/menuicon-frames.js` each come from a script in `scripts/`.

Code comments, docs and commit messages are in Simplified Chinese. If you don't write Chinese, that's no reason to stay away: pull requests, comments and commit messages in English are welcome too.

## Adding a new pet

[docs/ADDING-A-PET.md](docs/ADDING-A-PET.md) walks through it (in Chinese). In short, a species gets its own folder under `Sources/Maclings/Species/` with a renderer and one file holding all of its data, plus one entry in `SpeciesRegistry.swift`.

If the character belongs to someone else, say who owns it and where your artwork comes from, and add it to [NOTICE.md](NOTICE.md).

## Artwork and trademarks

The [MIT License](LICENSE) covers the code only. Clawd belongs to Anthropic and Codex belongs to OpenAI, and Maclings isn't affiliated with either company. [NOTICE.md](NOTICE.md) lists the files this applies to.

---

## 中文摘要

- 环境：Apple Silicon、macOS 14+、Xcode 15.3+。`swift build` 编译，`scripts/build.sh` 打包（默认是 release）。
- 测试请用 debug 版，并用 `MACLINGS_DATA_DIR` 指向临时目录。release 版不认这个变量，会写进正式的宠物数据目录。
- 改之前先在干净的代码上跑一次 `scripts/verify.sh --baseline`，提交前跑 `scripts/verify.sh`。有意改了外形时快照会不一样，看过确认后在 PR 里说明。
- 最重要的约定：行为和外形分开；用户能看到的文字三种语言都写（`L(...)`）；调试功能只放在 `#if DEBUG` 里；不让用户直接给宠物下命令；存进用户档案的标识符不能改名。完整约定见 [AGENTS.md](AGENTS.md)。
- 代码注释、文档和提交信息用简体中文，英文 PR 也欢迎。
- 加新宠物看 [docs/ADDING-A-PET.md](docs/ADDING-A-PET.md)，素材和商标说明看 [NOTICE.md](NOTICE.md)。大的改动请先开 issue 商量。
