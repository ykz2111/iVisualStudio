# Buttons

Pill buttons in the existing badge style: 176×32 (or 128×32) artboard, `#05080E` fill, 1 px outline in the brand colour, a 1.5 px line glyph, and `SF Pro Text` 600 label.

## Status

| Button | File | Colour | Used in the app |
|---|---|---|---|
| Codespaces | `codespaces.svg` | `#14F1D9` | Connect → GitHub Codespaces header |
| GitLab IDE | `gitlab-ide.svg` | `#FC6D26` | Connect → Web IDEs header |
| SSH DevContainers | `ssh-devcontainers.svg` | `#34D399` | Connect → SSH header |
| OpenVSCode Server | `openvscode-server.svg` | `#38BDF8` | Drafted, not wired: the app has no OpenVSCode entry |
| JetBrains Gateway | `jetbrains-gateway.svg` | `#A855F7` | Drafted, not wired: the app has no JetBrains entry |
| Visual Studio | `visual-studio.svg` | `#007ACC` | Drafted, not wired: the app has no Visual Studio entry |

Each wired button has an image set in `ios/iDE/Assets.xcassets` (`Badge<Name>.imageset`) and is shown by `badge(...)` in `ConnectScreen.swift`.

The glyphs are simple approximations, not official logos. Check the trademark and brand-usage rules of GitHub, GitLab, Microsoft, JetBrains and OpenVSCode before shipping these in the App Store build or the public README.
