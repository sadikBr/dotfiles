# Midnight Bloom for IntelliJ IDEA

A complete dark theme matching the Midnight Bloom terminal, Zed, Obsidian, Zen, and Quran palettes. Navy editor backgrounds, soft blue controls and function names, lavender focus rings, teal operators, green strings, and sand-colored numbers and types.

The interface inherits IntelliJ's **Islands Dark** layout, with slightly raised outer window surfaces and matching editor tabs, project trees, popups, and tool windows. The editor scheme also includes Java syntax, console ANSI colors, readable comments, search highlights, diagnostics, and diff colors.

Built for IntelliJ Platform **2025.3 and later**, including the installed IntelliJ IDEA **2026.2.3**. The package contains only theme resources and a plugin descriptor.

## Use

The plugin is installed in this machine's IntelliJ IDEA 2026.2 plugin directory. Restart IntelliJ, then open **Settings → Appearance & Behavior → Appearance** and choose **Midnight Bloom**. The theme includes the matching editor color scheme. You can also choose it under **Settings → Editor → Color Scheme**.

For another IntelliJ installation:

1. Open **Settings → Plugins**.
2. Open the gear menu and choose **Install Plugin from Disk**.
3. Select `dist/midnight-bloom-1.0.0.zip`, then restart when prompted.
4. Select **Midnight Bloom** in Appearance.

To use only the editor colors, import `Midnight Bloom.icls` through **Editor → Color Scheme → gear menu → Import Scheme**.

## Build and edit

Edit `resources/themes/midnight-bloom.theme.json` for interface colors and `resources/themes/midnight-bloom.xml` for editor colors. Then run:

```sh
python3 build.py
```

The builder creates a plugin JAR, an installable ZIP, and the standalone `Midnight Bloom.icls` file without downloading dependencies.

## Remove

Choose another appearance theme, then uninstall **Midnight Bloom** from Settings → Plugins. The reusable files remain in dotfiles.

## References

- [JetBrains theme plugin structure](https://plugins.jetbrains.com/docs/intellij/theme-structure.html)
- [JetBrains Islands theme guidance](https://plugins.jetbrains.com/docs/intellij/supporting-islands-theme.html)

## Palette

| Role | Color |
| --- | --- |
| Editor background | `#171B24` |
| Project tree | `#141820` |
| Raised surfaces | `#232A38` |
| Selection | `#354158` |
| Text | `#D8DEE9` |
| Blue | `#8CAAEE` |
| Lavender | `#B7A5E8` |
| Teal | `#81C8BE` |
| Green | `#A6D189` |
| Sand | `#E5C890` |
| Coral | `#E78284` |
