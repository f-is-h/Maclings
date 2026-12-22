# NOTICE

Maclings is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by Anthropic or OpenAI.

The [MIT License](LICENSE) covers the source code of this project. It does **not** cover the characters below or artwork that depicts them.

## Characters and artwork

**Clawd** belongs to Anthropic.

- `Sources/Maclings/Species/Clawd/ClawdSprites.swift` contains the original animation frames, extracted from the Claude desktop app with `scripts/extract-clawd.py`.
- The other Clawd poses in this repository are drawn to match them.

**Codex** belongs to OpenAI.

- The renderer in `Sources/Maclings/Species/Codex/` (`CodexRenderer.swift` and its extensions) is a vector redraw based on the look and frame timing of the pet in the ChatGPT desktop app. No original image files are included.

Images made from these characters are not covered by the MIT License either: `Website/site/pets/`, `Website/site/og.png`, `Website/site/menuicon-frames.js`, `Sources/Maclings/UI/MenuBarIconFrames.swift`, `docs/media/`, `Resources/AppIcon-1024.png`, `Resources/Maclings.icns` and `scripts/dmg/`.

If you represent one of the owners and have a concern, please [open an issue](https://github.com/f-is-h/Maclings/issues).

## Third-party software and data

- [Sparkle](https://sparkle-project.org) handles updates. Its license is in [Resources/ThirdPartyLicenses.txt](Resources/ThirdPartyLicenses.txt) and ships inside the app.
- Weather data by [Open-Meteo.com](https://open-meteo.com), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

---

## 中文说明

Maclings 是非官方的同人项目，与 Anthropic、OpenAI 没有关联，也没有得到它们的认可或赞助。MIT 许可证只覆盖本项目的代码，不覆盖 Clawd（属于 Anthropic）和 Codex（属于 OpenAI）的角色形象，以及上面列出的相关图像。其中 `ClawdSprites.swift` 是从 Claude 桌面版提取的原版逐帧数据；Codex 是照着 ChatGPT 桌面版里的形象重画的矢量图，不含原版图片文件。
