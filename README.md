# Carscreen

![The Carscreen widget and its popup in the Omarchy bar, on the car screen with two known cars](preview.png)

Omarchy bar widget for [carscreen](https://github.com/xymbol/carscreen), which uses a car's
CarPlay screen as a second monitor for an Omarchy laptop. The widget shows the session in the
bar; its popup has the "connect to my cars" switch, your cars (click one to connect), "Pair a
car" with the code to compare, and where the internet comes from.

## Needs carscreen

The widget is a client of the carscreen daemon's control socket,
`$XDG_RUNTIME_DIR/carscreen/control.sock`. Install carscreen from its package first:

```sh
git clone https://github.com/xymbol/carscreen && cd carscreen &&
  git checkout 487c6e6e417b4720de1b6112cf71d5d072515096 &&
  cd pkgbuild && makepkg -si
```

The checkout pins the package recipe to one commit, and makepkg builds carscreen's
tagged release, checked against the checksum in its PKGBUILD. The AUR is closed to new
accounts for now; an AUR package may follow if that changes.

Without carscreen the widget shows a car with a slash, and its popup says what carscreen is,
with a button to the project page. When carscreen is installed but not running, the popup lists
anything this computer is missing (`carscreen-check`) and has "Turn on carscreen" (`systemctl
--user enable --now carscreen.service`). While carscreen runs with no car session or pairing
under way, "Turn off carscreen" at the bottom of the popup turns it off again.

The widget installs nothing and needs no root; it runs `carscreen-check`, `systemctl --user`
and `xdg-open` for the project page, nothing else. carscreen's package holds its root helper
and polkit action. carscreen also works without the widget, through the `carscreen` command.

## Install

```sh
omarchy plugin add https://github.com/xymbol/carscreen-plugin --enable
```

## Remove

```sh
omarchy plugin remove io.github.xymbol.carscreen
```

Removing the widget leaves carscreen installed; carscreen's `./uninstall.sh` removes it.

## States

| State | Icon |
| --- | --- |
| not installed | car with a slash |
| not running, or no car with the switch off | car with a slash, dimmed |
| waiting, car found, connecting, the car is using the screen | car |
| on the car screen | car connected |
| error | car with a slash, urgent color |

Icons are generic car glyphs from the Nerd Font's Material Design Icons; Apple's CarPlay logo
is not used. Strings are in `i18n/`: English, Spanish and French; other languages fall back to
English.

## Development

The control protocol is carscreen's `libs/control/SPEC.md`. carscreen's
`tools/control-stub.py --auto` stands in for the daemon and plays the car's side, so the
widget can be worked on without a car. Link a checkout instead of installing it:

```sh
ln -sfn "$PWD" ~/.config/omarchy/plugins/io.github.xymbol.carscreen
omarchy plugin validate .
```

The shell reloads the plugin on save; `omarchy restart shell` clears stale QML IPC handlers
after bigger edits.

## Versions

The plugin follows carscreen's version: both start at 0.1.0 and are released together, so a
plugin version works with the carscreen release of the same number. It speaks carscreen's
control protocol 0.1 (`libs/control/SPEC.md`).

Changes in each release are in
[carscreen's changelog](https://github.com/xymbol/carscreen/blob/master/CHANGELOG.md).

## License

MIT, see LICENSE. CarPlay is a trademark of Apple Inc.; carscreen is an independent project,
not affiliated with or endorsed by Apple.
