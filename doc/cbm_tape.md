# CBM Tape Pi & Cassette Audio Tools

The *Install* menu entry *cbm-tape* (index `130`) prepares RetroNAS as a
cassette library and audio player for Commodore Datasette machines and other
8-bit cassette ports.

Supported machines include the C64, VIC-20, C16, Plus/4, PET, ZX Spectrum,
MSX, Atari 8-bit, BBC Micro, and Apple II. RetroNAS does **not** include
commercial tape dumps. Copy images from media you own.

## Folders

```
{{ retronas_path }}/commodore/tapes/     C64, VIC-20, C16, Plus/4, PET
{{ retronas_path }}/commodore/tapes/c64
{{ retronas_path }}/commodore/tapes/vic20
{{ retronas_path }}/commodore/tapes/c16
{{ retronas_path }}/commodore/tapes/plus4
{{ retronas_path }}/commodore/tapes/pet
{{ retronas_path }}/cassette/            other 8-bit cassette ports
{{ retronas_path }}/cassette/zxspectrum
{{ retronas_path }}/cassette/msx
{{ retronas_path }}/cassette/atari
{{ retronas_path }}/cassette/bbc
{{ retronas_path }}/cassette/apple2
{{ retronas_path }}/cassette/wav
```

Accepted files: `.tap`, `.t64`, `.tzx`, `.cas`, `.wav`, `.mp3`.

## Everyday tools

The installer adds the packages used for cassette work:

| Tool | Role |
| --- | --- |
| `sox` | Convert WAV/MP3 and resample for cassette playback |
| `alsa-utils` (`aplay`) | Play audio through the jack or a USB DAC |
| `python3` | TAP / T64 / TZX / CAS to WAV conversion and the web player |
| `retronas-cassette` | Status, listing, conversion, playback, web URL |

Recommended extras already in other RetroNAS menus: Samba or SFTP to copy
tapes from a modern PC, and a USB DAC if the Pi analog jack is noisy.

## Conversion

```
/opt/retronas/bin/retronas-cassette to-wav game.tap
/opt/retronas/bin/retronas-cassette to-wav game.t64
/opt/retronas/bin/retronas-cassette to-wav game.tzx
/opt/retronas/bin/retronas-cassette to-wav game.cas
```

- `.tap` Commodore pulse dumps become a square-wave WAV at 44100 Hz.
- `.t64` extracts the first PRG and encodes a KERNAL-style Commodore tape WAV.
- `.tzx` renders ZX Spectrum standard, turbo, tone, and pulse blocks.
- `.cas` renders MSX cassette bytes as 1200 baud Kansas City audio.
- `.wav` / `.mp3` are normalised to mono cassette WAV (`sox` for MP3).

## Playback: 3.5 mm cassette adapter

Most 8-bit machines load from a cassette deck line-in, not from a digital
file. Convert the image, then play the WAV into the cassette port:

1. Convert with `retronas-cassette to-wav`.
2. Plug a 3.5 mm cassette adapter (or a cassette deck with line-in) into the
   RetroNAS audio jack or USB DAC.
3. Put the adapter in the computer's cassette deck, or wire line-out to the
   cassette EAR / READ pin through a suitable attenuator.
4. Type `LOAD` (Commodore), `LOAD ""` / `LOAD "NAME"` (Spectrum / MSX), or
   the machine's cassette load command.
5. Start playback:

```
/opt/retronas/bin/retronas-cassette play game.tap --device default
```

`--device` is an ALSA name such as `default`, `hw:0,0`, or a USB DAC
(`aplay -l` lists cards). Keep the volume moderate: cassette inputs expect
a line-level or earphone-level signal, not a speaker amp.

On a C64 / VIC-20 the Datasette plug uses READ (EAR), WRITE, MOTOR, SENSE,
and GND. A passive adapter that feeds audio into READ is enough for LOAD.
Saving back to a file needs a capture interface and is outside this module.

## C64 Datasette / CBM Tape Pi wiring

[CBM Tape Pi](https://github.com/RhinoDevel/cbmtapepi) (RhinoDevel, v1.7.0)
turns a Raspberry Pi into a Datasette-port storage device for CBM/PET,
VIC-20, and C64. The official interface uses discrete transistors (3x NPN,
1x PNP, 10x 10k resistors, one LED) and five tape-port wires. Follow the
upstream diagrams:

- Raspberry Pi GPIO connections
- Commodore cassette port connections

Do **not** connect Pi GPIO directly to the 5 V Commodore tape port. Use the
transistor interface. Power the Pi first, then the Commodore; shut the
Commodore down first.

CBM Tape Pi v1.7.0 is **bare-metal** firmware (`kernel.img`). It cannot run
beside RetroNAS Linux on the same Pi. Typical setups:

1. **Audio path (this module):** RetroNAS Linux stores TAP/TZX/CAS files,
   converts them to WAV, and plays them into a cassette adapter.
2. **CBM Tape Pi path:** a dedicated Pi (or a second SD card) runs the
   official CBM Tape Pi image for PRG load/save over the tape port.
3. **GPIO trigger (optional):** if a CBM Tape Pi style interface is wired
   to this RetroNAS Pi, enable the motor watcher so pressing PLAY / starting
   the Datasette motor starts the selected WAV.

Default GPIO (BCM), matching the usual CBM Tape Pi / PCB notes, all
configurable in `/etc/retronas/cbmtapepi.conf`:

| Signal | BCM | Role |
| --- | --- | --- |
| READ | 11 | Commodore WRITE to Pi (capture) |
| WRITE | 10 | Pi to Commodore READ (playback) |
| SENSE | 9 | Datasette button sense |
| MOTOR | 25 | Motor line, used as the playback trigger |

```
retronas_cbm_tape_gpio_enable: false
retronas_cbm_tape_gpio_read: 11
retronas_cbm_tape_gpio_write: 10
retronas_cbm_tape_gpio_sense: 9
retronas_cbm_tape_gpio_motor: 25
```

Set `retronas_cbm_tape_gpio_enable: true` and
`retronas_cbm_tape_gpio_selected` to a tape path, then re-run the installer.
The Linux port of CBM Tape Pi is still upstream work-in-progress and is not
installed here.

## Phone / browser trigger

`retronas-cassette-web.service` speaks plain HTTP/1.0 on TCP **8121**
(configurable). Open the URL from a phone while sitting at the vintage
computer:

```
/opt/retronas/bin/retronas-cassette web-info
```

The page lists tapes and has Play / Stop. TCP 8121 is opened in the retro
and modern firewalld zones, including multi-NIC / VLAN layouts.

Set `retronas_cbm_tape_web_enable: false` to skip the web service.

## Helper

```
/opt/retronas/bin/retronas-cassette status
/opt/retronas/bin/retronas-cassette list
/opt/retronas/bin/retronas-cassette to-wav <file>
/opt/retronas/bin/retronas-cassette play <file> [--device <alsa-dev>]
/opt/retronas/bin/retronas-cassette web-info
```

The same helper is installed as `/opt/retronas/scripts/cbm_tape.sh` for the
RetroNAS menu.

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_cbm_tape_commodore_path: "/data/retronas/commodore/tapes"
retronas_cbm_tape_cassette_path: "/data/retronas/cassette"
retronas_cbm_tape_web_enable: true
retronas_cbm_tape_web_host: "0.0.0.0"
retronas_cbm_tape_web_port: 8121
retronas_cbm_tape_alsa_device: "default"
retronas_cbm_tape_gpio_enable: false
```

Helper settings also live in `/etc/retronas/cassette.conf`.

Tests: `scripts/test-cbm-tape.sh`.
