# hyprmic

Microphone processing control for [Hyprland](https://hyprland.org), on top of [EasyEffects](https://github.com/wwmm/easyeffects).

Vendor apps like Logitech G HUB (Blue VO!CE) make USB microphones sound "broadcast" by running a DSP chain on the PC:
high-pass, noise reduction, gate, de-esser, compressor, EQ and limiter. The microphone itself is a standard USB Audio Class
device, so on Linux there is no driver to port: EasyEffects already has every one of those effects. hyprmic gives it a
desktop face:

- **One command at login** (`hyprmic start`): installs the bundled presets, starts EasyEffects in service mode, loads your preset.
- **Toggle processing** on/off to compare with the raw mic, **cycle presets**, **mute**, **change the mic gain**, **hear yourself**.
- **Waybar module** with JSON status (`on`, `bypass`, `muted`, `offline` classes) refreshed instantly by signal.
- **Notifications** (swaync, mako, dunst... anything libnotify) that replace each other instead of piling up.
- **A menu** (`hyprmic menu`, also "Hyprmic" in rofi, wofi, walker or fuzzel) with every action, for when you
  don't remember the key bindings.
- A tuned **"Yeti Nano - Broadcast"** preset as a starting point; it works with any USB microphone.

It is a small Bash script: no daemon of its own, nothing running at idle besides EasyEffects.

## Install

Arch Linux (builds the latest `main`):

```sh
git clone https://github.com/daniel-baf/hyprmic
cd hyprmic/packaging/aur/hyprmic-git
makepkg -si
```

Anywhere else (needs `easyeffects`, `lsp-plugins` (LV2), `calf`, `jq`, `pactl`; `notify-send` optional):

```sh
sudo make install            # PREFIX=/usr by default
```

## Usage

```text
hyprmic start                      install missing presets, start EasyEffects, load the default preset
hyprmic stop                       quit EasyEffects
hyprmic toggle | on | off          processing on/off (EasyEffects global bypass)
hyprmic preset [list|next|NAME]    show, cycle or load an input preset
hyprmic mute                       toggle mute on the physical microphone
hyprmic gain [+N|-N|N]             show or set the microphone gain in % (0-100)
hyprmic monitor                    toggle hearing yourself (use headphones)
hyprmic menu                       all of the above from a launcher menu
hyprmic status [--waybar]          print the state, or JSON for Waybar
hyprmic install-presets [--force]  copy bundled presets (--force overwrites your edits)
```

> `toggle` uses EasyEffects' *global* bypass, so it also bypasses output effects if you use any.

### Hyprland (`hyprland.lua`)

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("hyprmic start")
end)

hl.bind("SUPER + F9",  hl.dsp.exec_cmd("hyprmic toggle"))
hl.bind("SUPER + F10", hl.dsp.exec_cmd("hyprmic preset next"))
hl.bind("SUPER + F11", hl.dsp.exec_cmd("hyprmic monitor"))
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("hyprmic mute"), { locked = true })
```

With `hyprland.conf`: `exec-once = hyprmic start` and `bind = SUPER, F9, exec, hyprmic toggle`, etc.

### Waybar

```jsonc
"custom/hyprmic": {
    "exec": "hyprmic status --waybar",
    "return-type": "json",
    "interval": 5,
    "signal": 11,
    "on-click": "hyprmic toggle || hyprmic start",
    "on-click-right": "hyprmic preset next",
    "on-click-middle": "hyprmic mute",
    "on-scroll-up": "hyprmic gain +5",
    "on-scroll-down": "hyprmic gain -5",
    "tooltip": true
}
```

```css
#custom-hyprmic.on      { color: @accent_color; }
#custom-hyprmic.bypass  { color: @theme_fg_color; }
#custom-hyprmic.muted,
#custom-hyprmic.offline { color: @warning_color; }
```

The icons are Nerd Font glyphs (`nf-md-microphone*`). Every command that changes something sends `RTMIN+11` to Waybar.

## Configuration

Environment variables, or the same names in `~/.config/hyprmic/config` (a shell file; the environment wins):

| Variable         | Default                 | Meaning                                         |
|------------------|-------------------------|-------------------------------------------------|
| `HYPRMIC_PRESET` | `Yeti Nano - Broadcast` | input preset loaded by `start`                  |
| `HYPRMIC_SOURCE` | default source          | PipeWire/PulseAudio source for `mute` and `gain` |
| `HYPRMIC_SIGNAL` | `11`                    | Waybar refresh signal (`RTMIN+N`)               |
| `HYPRMIC_NOTIFY` | `1`                     | `0` disables notifications                      |
| `HYPRMIC_LAUNCHERS` | `walker rofi wofi fuzzel` | launchers `menu` tries, first installed wins |
| `HYPRMIC_MENU`   | —                       | full launcher command instead, prompt appended (`"rofi -dmenu -i -p"`) |

```sh
# ~/.config/hyprmic/config
HYPRMIC_PRESET="Yeti Nano - Broadcast"
HYPRMIC_SOURCE="alsa_input.usb-Blue_Microphones_Yeti_Nano_XXXX.analog-stereo"   # pactl list sources short
```

## The bundled preset

`presets/Yeti Nano - Broadcast.json`, in chain order:

| Effect          | Settings                                                                   |
|-----------------|----------------------------------------------------------------------------|
| High-pass       | 90 Hz, 12 dB/oct: removes rumble, desk knocks and plosive thumps            |
| RNNoise         | neural noise suppression with voice detection                              |
| Gate            | threshold −50 dB, −15 dB reduction, 5 ms attack, 150 ms release              |
| De-esser        | wide, around 6–7 kHz                                                       |
| Compressor      | 3.5:1 at −20 dB, 10 ms attack, 100 ms release, +4 dB makeup                 |
| Equalizer       | +2 dB @ 120 Hz (body), −2 dB @ 350 Hz (mud), +2 dB @ 4 kHz (presence), +1.5 dB shelf @ 11 kHz (air) |
| Limiter         | −1 dBFS ceiling                                                            |

Tune it in the EasyEffects window, with `hyprmic monitor` on and headphones, then save it under a new name so
`install-presets --force` never overwrites your version. Set the mic gain first (`hyprmic gain 85`): too low and the chain
amplifies the noise floor, too high and the mic clips before any effect can help.

## Tests

```sh
make test
```

The suite stubs `easyeffects`, `pactl`, `pgrep`, `pkill` and `notify-send`, so it never touches your audio setup.

## License

MIT
