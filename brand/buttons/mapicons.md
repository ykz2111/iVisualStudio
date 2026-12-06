# Connection badges

Five scalable, two-times-resolution SVGs for the existing pill style (`#05080E` fill, 1 px outline, original geometric glyph, SF Pro Text label). The artwork uses product names descriptively, not third-party logos or endorsements.

| Badge | SVG | Where it appears | What it does |
|---|---|---|---|
| GitHub Codespaces | `codespaces.svg` | Connections → Codespaces | Opens a listed Codespace or a GitHub Codespaces link. |
| GitLab Web IDE | `gitlab-ide.svg` | Connections → GitLab | Opens the specified GitLab project in its browser IDE. |
| OpenVSCode Server | `openvscode-server.svg` | Connections → OpenVSCode Server | Opens an existing HTTPS server URL; it does not deploy one. |
| SSH DevContainers | `ssh-devcontainers.svg` | Connections → SSH | Connects to an SSH host; a dev container must already expose SSH. |
| Visual Studio | `visual-studio.svg` | Connections → Visual Studio note | Explains that the Windows desktop IDE is unavailable here; the action opens the separate VS Code for the Web product. |

Use [playground.html](playground.html) to edit the labels, glyphs, palette, and width, then download an SVG or a 2×/4×/8× PNG. PNG scale uses the badge’s logical dimensions (the SVG viewBox). For a 128 × 32 badge, those options produce 256 × 64, 512 × 128, and 1024 × 256 px. The editor displays the exact output dimensions. Exported edits do not change the checked-in assets automatically. JetBrains is intentionally excluded.

These generic line glyphs are not official provider logos. For trademark guidance see [GitHub](https://brand.github.com/foundations/logo), [GitLab](https://handbook.gitlab.com/handbook/marketing/brand-experience/trademark-guidelines/), and [Microsoft](https://www.microsoft.com/en-us/legal/intellectualproperty/trademarks). Names describe interoperability, not sponsorship. GITLAB is a trademark of GitLab Inc. in the United States and other countries and regions. Microsoft and Visual Studio are trademarks of the Microsoft group of companies.
