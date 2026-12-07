# Plugin settings (iDE)

Per-project plugin configuration for the plugins installed at project scope.
Each file is `.claude/<plugin-name>.local.md`: YAML frontmatter for structured
config, markdown body for extra context fed back to the agent.

| File | Plugin | Owns |
|---|---|---|
| `frontend-design.local.md` | `frontend-design` | Design tokens, dials, layout arithmetic, anti-patterns |
| `superpowers.local.md` | `superpowers` | Workflow gates and the real build/test commands |

## Rules

- **Local files.** `.claude/*.local.md` is gitignored. These are per-machine
  settings, not shared config — change them freely, they never reach a commit.
- **One file per plugin**, named exactly after the plugin.
- **Flat frontmatter.** Keys are `snake_case` scalars or inline lists, so
  `scripts/plugin-settings.sh` can read any single field without a YAML parser.
- **Quick exit.** If the file is missing, or `enabled: false`, the plugin skips
  its hook or command and the agent falls back to the repo defaults.
- **Restart after editing.** Hooks read settings at load time; a session that
  already started keeps the old values.

## Reading a setting

```bash
scripts/plugin-settings.sh list
scripts/plugin-settings.sh get frontend-design grid_columns
scripts/plugin-settings.sh get superpowers build_command
scripts/plugin-settings.sh enabled superpowers
scripts/plugin-settings.sh validate frontend-design
```

## Adding a new plugin's settings

1. Create `.claude/<plugin-name>.local.md` with frontmatter fields the plugin
   actually reads, plus a body with the context an agent should always see.
2. Set `enabled: true` and keep the remaining keys flat.
3. Validate: `scripts/plugin-settings.sh validate <plugin-name>`.
4. Reference it from the plugin's hook, command, or agent with the quick-exit
   pattern — file missing or `enabled: false` means "use the defaults".
