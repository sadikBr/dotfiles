# Midnight Bloom for Zen

A dark companion to the Midnight Bloom Alacritty, Zed, Obsidian, and Quran themes. Deep navy surfaces, soft blue accents, lavender focus rings, teal activity indicators, and off-white text.

Built against the CSS variables bundled with Zen **1.22.3b** (Firefox 156). The theme preserves Zen's layouts, tab groups, favicons, and private-browsing indicators. High-contrast mode takes precedence. Workspace backgrounds use the Midnight Bloom palette while the theme is installed.

## Files

- `userChrome.css`: sidebar, tabs, address bar, toolbar, menus, and controls.
- `userContent.css`: new tab, home, blank page, settings, add-ons, downloads, and private-browsing start page. Regular websites retain their own styles.

## Install in another profile

1. Open `about:support` in Zen and open its **Profile Folder**.
2. Create a `chrome/midnight-bloom` folder in that profile and copy both CSS files into it. On this machine, that folder is a symlink to this dotfiles directory.
3. Add this line at the beginning of `chrome/userChrome.css` (after `@charset`, if present):

   ```css
   @import url("midnight-bloom/userChrome.css");
   ```

4. Add the matching import at the beginning of `chrome/userContent.css`:

   ```css
   @import url("midnight-bloom/userContent.css");
   ```

5. In `about:config`, set `toolkit.legacyUserProfileCustomizations.stylesheets` to `true` and `zen.view.window.scheme` to `0` (dark). Alternatively, append the following to the profile's `user.js`:

   ```js
   // BEGIN Midnight Bloom
   user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
   user_pref("zen.view.window.scheme", 0);
   // END Midnight Bloom
   ```

6. Fully quit and reopen Zen. The CSS loads on startup.

This follows [Zen's custom CSS guide](https://docs.zen-browser.app/guides/live-editing). Developer tools and remote debugging are not needed to use the theme.

## Remove

Remove the two import lines and the Midnight Bloom block from `user.js`, then restart. To restore automatic appearance, reset `zen.view.window.scheme` in `about:config`. Other profile settings and Zen Mods are independent of these theme files.

## Palette

| Role | Color |
| --- | --- |
| Background | `#171B24` |
| Sidebar | `#141820` |
| Surface | `#1E2430` |
| Raised surface | `#232A38` |
| Foreground | `#D8DEE9` |
| Muted text | `#A0ABC0` |
| Blue | `#8CAAEE` |
| Lavender | `#B7A5E8` |
| Teal | `#81C8BE` |
| Border / selection | `#354158` |
