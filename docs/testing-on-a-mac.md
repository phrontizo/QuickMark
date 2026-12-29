# Testing a build on a Mac

How to install a release candidate, what to check, and how to go back.

## Install

1. Open the [releases page](https://github.com/phrontizo/QuickMark/releases) and download the DMG of the newest pre-release, for example `QuickMark-v1.2.0-rc.1.dmg`.
2. Quit QuickMark if it is open. Open the DMG, drag QuickMark to Applications and choose Replace.
3. Open QuickMark once. It should list all three extensions as enabled.
4. Reset Quick Look, which otherwise may keep using the old version:

   ```bash
   qlmanage -r && qlmanage -r cache && killall Finder
   ```

5. Check which version is in use. This should print the new version number and a path in `/Applications`:

   ```bash
   pluginkit -mv -i com.phrontizo.QuickMark.QuickMarkPreview
   ```

   A release candidate has the same version number as the final release. To tell two candidates apart, compare their build numbers:

   ```bash
   defaults read /Applications/QuickMark.app/Contents/Info CFBundleVersion
   ```

## Check

CI checks that previews appear in Quick Look and that the app opens a diagram. It can't click, switch settings or judge how something looks. The files are in `TestFiles/`. Select each one in Finder and press Space.

- [ ] A Markdown file opens with its contents, local images and any embedded draw.io diagram.
- [ ] Clicking a table of contents entry scrolls to it, and the highlighted entry follows as you scroll.
- [ ] Text copied from a Markdown preview with Command-A and Command-C leaves out the table of contents.
- [ ] A web link opens in the browser. A link to another `.md` file opens in the preview.
- [ ] `sample.drawio` opens at a size that fits the diagram, with two connectors. Making the window smaller shrinks the diagram, and pinching zooms in.
- [ ] `multi-page.drawio` switches pages from its tabs. Each page fits the window, and the tabs keep their size. The Icons page shows an AWS icon and an Azure icon, also without an internet connection.
- [ ] A JSON, YAML, TOML and XML file each open with colours and line numbers. Text copied from one keeps its blank lines and leaves out the line numbers.
- [ ] A JSON file of about 20 KB appears as quickly as a small one. Its long lines wrap, without a horizontal scroll bar.
- [ ] Moving through several files with the arrow keys while the preview is open shows each one, without a blank window.
- [ ] The QuickMark app shows a switch next to each of its three headings. Switching off Markdown previews there makes a Markdown file open as plain text or in another app's preview, and the switch agrees with System Settings. Switching it on again brings the preview back.
- [ ] Right-clicking `multi-page.drawio` and choosing Open With > QuickMark shows it in a window that fits the diagram, without the settings window. The page tabs, pinching, View > Zoom In (also with Command-=) and View > Fit to Window work. QuickMark > Settings opens the settings, and closing the last window quits the app.
- [ ] Two diagrams opened at once appear in two windows. The second is a little lower and to the right, so both title bars are visible.
- [ ] A diagram that was double-clicked before still opens in the same app as before the update.
- [ ] Previews follow the system when you switch between light and dark, and the appearance settings in the QuickMark app override it.

If a preview stays blank, this shows what the extensions logged in the last five minutes:

```bash
sudo log show --last 5m --predicate 'process BEGINSWITH "QuickMark"'
```

If a preview takes long to appear, copy the file to the desktop and try again. Finder can be slow to preview a file in another app's private folder, such as one in `~/Library/Group Containers`.

If only one kind of file shows the standard preview or an icon, another app may have declared its own type for it. Send the output of this with your report, because the type has to be listed in `project.yml`:

```bash
mdls -name kMDItemContentType path/to/the/file
```

## Go back

Download the DMG of the last full release from the same page, for example v1.1.1. Install it over the candidate, then reset Quick Look as above.
