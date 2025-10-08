copy-path
=========

Small macOS helpers to get a file path for images copied via QQ and paste it as text in Terminal, while still pasting as an image/file in other apps when desired.

Tools
-----

- `qqclip` — One‑shot: puts the newest image in QQ temp folder on the clipboard (as file object + text path). Terminal paste = path; other apps paste = image/file.
- `qqclip_watch.sh` — Watcher: when running, watches the QQ temp folder and continuously writes the latest image path to the clipboard (text). Stop it when you need to paste images again.
- `copy` — Convenience wrapper: `copy` starts the watcher; `copy stop` stops it; `copy status` shows state; `copy once` does one update without staying resident.
- `copy_clipboard_item_path.swift` — Helper used by `qqclip`, writes both file object and text to the clipboard.

QQ temp folder path used by default:

```
/Users/apple/Library/Containers/com.tencent.qq/Data/tmp
```

Update it in scripts if your user name is different.

Usage
-----

- One‑shot (recommended):
  - `./qqclip` — find newest QQ image and update clipboard (file object + text path)
  - Paste in Terminal to get a path; paste in other apps to get the image/file

- Watcher (optional):
  - Start: `./copy` (or `./qqclip_watch.sh`)
  - Stop: `./copy stop` (or Ctrl+C in the watcher terminal)
  - Status: `./copy status`
  - One time: `./copy once`

Install to PATH (optional)
-------------------------

```
mkdir -p ~/bin
ln -sf "$(pwd)/qqclip" ~/bin/qqclip
ln -sf "$(pwd)/copy" ~/bin/copy
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc
```

License
-------

MIT
