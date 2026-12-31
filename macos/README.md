# LayerDeck Menu

A small Mac app that lives in the menu bar and shows what your printer is doing right now, using the LayerDeck you already run. Click the icon and you get the same things the printer's own screen shows: the model, how far along the print is, the layer, the time left, the temperatures, and which spool is loaded and how much is left on it.

<p>
<img src="../docs/screenshots/menubar-light.png" alt="LayerDeck Menu showing a print at 41 percent" width="300">
<img src="../docs/screenshots/menubar-dark.png" alt="The same popover in dark mode" width="300">
</p>

It only reads. There is no Pause or Stop button, because LayerDeck never sends a command to a printer.

- Shows the progress next to the icon while something prints, for example `41%` (you can turn this off).
- A picker for your printers if you have more than one.
- When a printer is idle, it shows the last print instead.
- Light and dark mode, and an optional "open when I log in".
- Needs macOS 13 or later. One download works on Apple Silicon and Intel Macs.

## Install

1. Download `LayerDeck-Menu-1.4.1-macOS.zip` from the [Releases page](https://github.com/rupokify/LayerDeck/releases), open it, and drag **LayerDeck Menu** into your **Applications** folder.
2. Open it the first time like this. The app isn't sold through the App Store and isn't notarised by Apple, so macOS asks you to confirm once:
   - **macOS 13 and 14:** right-click (or Control-click) the app, choose **Open**, then **Open** again.
   - **macOS 15 and later:** double-click the app. macOS says it can't verify it. Open **System Settings → Privacy & Security**, scroll down to the message about LayerDeck Menu and click **Open Anyway**. (Apple removed the right-click shortcut in macOS 15.)
   - Or, in Terminal: `xattr -dr com.apple.quarantine "/Applications/LayerDeck Menu.app"`.
3. A small layers icon appears in the menu bar. Click it, type the address you use to open LayerDeck in your browser (for example `192.168.1.20:8080`), and your user name and password if LayerDeck asks for them. Choose **Connect**.
4. The first time, macOS asks whether LayerDeck Menu may find devices on your local network. Choose **Allow**, or it can't reach LayerDeck.

You can only see your printers while your Mac can reach LayerDeck, at home or through your VPN.

## Your data

- The app talks to the address you give it. It has no analytics. The one other request it makes is the **update notice**: once a day it asks github.com for the newest version number of this app, and shows a quiet banner with a Download button when yours is older. It sends nothing about you, your printers or your prints, and it does nothing without internet. Switch it off in Settings, under *Tell me when a new version is out*. The × on the banner hides it for a week.
- Your LayerDeck password is kept in the macOS Keychain, not in a file.
- It signs in the same way your browser does, reads the printers' status and previews, and never changes anything.

## Remove it

Quit it from its own menu, drag it to the Bin, and, if you want to clear its settings, run `defaults delete app.layerdeck.menu` in Terminal and delete the **LayerDeck Menu** item in Keychain Access.

## Build it yourself

You need Xcode (or its command-line tools) on a Mac.

```sh
cd macos
./build.sh 1.4.1        # builds dist/LayerDeck Menu.app and a zip, for Apple Silicon and Intel
```

The code is a Swift package in `macos/LayerDeckMenu`:

- `Sources/LayerDeckKit`: talking to LayerDeck, the data model and the screens.
- `Sources/LayerDeckMenu`: the menu bar app itself.
- `Sources/layerdeck-snapshot`: a developer tool that draws the popover from a running LayerDeck into PNG files.
- `Tests`: unit tests. Run them with `cd macos/LayerDeckMenu && swift test`.

The app is signed ad hoc. That is enough to run, but it is not a Developer ID signature, which is why macOS asks you to confirm the first time.

## Licence

The same as LayerDeck: CC BY-NC-ND 4.0.
