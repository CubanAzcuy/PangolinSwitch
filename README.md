# Pangolin Switch

A macOS menu bar app that starts, quits and watches a list of programs. The list is one JSON file. Each item gets a
section in the menu with its state, Start or Quit, Open at Login, and Open Log.

It began as a switch for a Mac's Pangolin site (Newt). Nothing about that is built in any more: every item comes from
the file. `items.example.json` has a Pangolin site, Caddy and a port forward to Rex to start from.

## Build and install

    ./build.sh install

This builds `build/Pangolin Switch.app`, copies it to `/Applications` and opens it.
Needs the Swift toolchain (Xcode or the command line tools).

## The list

`~/.config/pangolin-switch/items.json`. The app reads the file again within 3 seconds of a change. **Edit Items…** in
the menu opens it, and makes an empty one when there is none. To start from the example:

    mkdir -p ~/.config/pangolin-switch && cp items.example.json ~/.config/pangolin-switch/items.json

    {
      "items": [
        {
          "name": "Pangolin",
          "service": { "label": "net.pangolin.site", "plist": "/Library/LaunchDaemons/net.pangolin.site.plist" },
          "log": "/var/log/pangolin/pangolin-site.log",
          "check": { "connection": 443 }
        },
        {
          "name": "My script",
          "run": ["~/bin/my-script.sh", "--port", "9000"],
          "folder": "~/bin",
          "env": { "MODE": "live" },
          "check": { "tcp": "127.0.0.1:9000" },
          "restart": true
        }
      ]
    }

| Key | Meaning |
| --- | --- |
| `name` | The heading in the menu, and the name for the terminal commands |
| `service` | A system launch service that is already installed: its `label` and its `plist` file. Changing it needs root |
| `run` | Instead of `service`: a command with its arguments. `~` at the start of an argument is the home folder |
| `folder` | The folder `run` starts in |
| `env` | More environment variables for `run` |
| `log` | The file **Open Log** opens. For `run`, what the command prints goes there; without `log`, to `~/Library/Logs/Pangolin Switch/NAME.log` |
| `check` | How to tell that it is alive, beyond the process running. One of the four below |
| `restart` | `true`: start it again when the check has failed three times in a row (about 9 seconds) |

Checks:

| Check | Passes when |
| --- | --- |
| `{ "tcp": "127.0.0.1:9000" }` | Something accepts a connection there |
| `{ "http": "http://127.0.0.1:80/" }` | The address gives any HTTP answer, a 404 too |
| `{ "command": ["/path/to/check.sh"] }` | The command ends with 0 |
| `{ "connection": 443 }` | The process holds an open connection to another computer's port 443 |

### How a `run` item is kept running

The app writes a launch agent for it, `~/Library/LaunchAgents/local.pangolin-switch.NAME.plist`, so macOS itself
starts it at login and starts it again whenever it ends, also while Pangolin Switch is not running. **Quit** unloads
it; **Open at Login** off keeps the file but tells macOS not to load it at login. An item taken out of the list is
stopped and its launch agent is deleted.

The `restart` watchdog is the app's own and works only while the app runs. For a system service it restarts only when
that needs no password (see the sudoers rule below); otherwise the menu says that the item is not answering.

## What the icon means

| Icon | State |
| --- | --- |
| network | The first item runs, and every running item passes its check |
| warning triangle | A running item fails its check |
| network with a slash | The first item is stopped or not installed |
| ellipsis | A change is under way |

The status is read every 3 seconds, without root.

## System services and the password

Changing a system service needs root, so macOS asks for an administrator password each time. To skip the password,
install the sudoers rule. The one here is for the example's two services, Pangolin and Caddy, and allows exactly the ten
`launchctl` commands the app uses for them:

    sudo install -m 440 -o root -g wheel pangolin-switch.sudoers /etc/sudoers.d/pangolin-switch
    sudo visudo -c

Another system service in the list needs its own five lines there.

## The Rex forward

The example list has `Rex forward`, which runs this app's own `forward 7777 SOCKET` command: it passes
`127.0.0.1:7777` on to the Rex server's socket (`~/Library/Application Support/rex/server.sock`). Rex listens only on
that socket, which a tunnel or a phone cannot reach, so a Pangolin resource or Caddy points at the port instead.

Everything that reaches the port has full access to Rex without signing in. It listens on this Mac only, so the
sign-in must be on what leads here: the Pangolin resource, or the VPN.

## From a terminal

    B="/Applications/Pangolin Switch.app/Contents/MacOS/PangolinSwitch"
    "$B" status
    "$B" start caddy
    "$B" quit rex forward
    "$B" login-off rex forward
    "$B" login-on rex forward
    "$B" forward 7777 "~/Library/Application Support/rex/server.sock"

Names are those of the list, in any case. `status` exits with 0 when the first item runs and passes its check and no
running item fails its check, else 1. `forward` runs until it is stopped.

## Limits

- It controls the Pangolin site service only, not a Pangolin client connection (`pangolin up client`) or the Pangolin
  macOS app.
- The `connection` check means an open TCP connection from the process to that port number on another computer. A
  site that forwards traffic to another machine on the same port can look connected while such a session is open.
- A `run` command starts with a short `PATH` (`/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`) and
  without the shell's settings. macOS may ask once whether the script may read folders such as Documents.

## License

Apache License 2.0, see `LICENSE`.
