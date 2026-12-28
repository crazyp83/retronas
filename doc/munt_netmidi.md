# UDP Network-MIDI Bridge for Munt

The *Install* menu entry *munt-netmidi* (index `124`) installs a dedicated
UDP Network-MIDI receiver for the existing RetroNAS **Munt** MT-32 module.
It listens for raw MIDI bytes and forwards them to the local ALSA sequencer
port created by `mt32d` (`MT-32:0`).

**The sound still comes out of the sound card of the RetroNAS machine.**
Install *munt* first and copy your own Roland ROMs into `bios/mt32`. This
bridge does not include or download those ROMs.

The older helper `retronas-munt-udp.service` from the Munt module uses the
same default port. Installing this bridge stops that helper so only one
process binds UDP **1999**. USB and serial MIDI from `munt-midi.service`
keep running.

## What it installs

| Path | Role |
| --- | --- |
| `/opt/retronas/bin/munt-netmidi-bridge` | UDP receiver daemon |
| `/opt/retronas/bin/retronas-munt-netmidi` | Helper CLI |
| `/opt/retronas/etc/retronas-munt-netmidi.conf` | Port, bind address, SysEx |
| `retronas-munt-netmidi.service` | systemd unit |
| firewalld service `retronas-munt-netmidi` | UDP 1999 in the retro zone |

Default listen address is `0.0.0.0:1999`. Change `UDP_PORT` or `UDP_BIND` in
the conf file, restart the service, and run the installer again so the
firewall rule matches.

Helper commands:

```
/opt/retronas/bin/retronas-munt-netmidi status
/opt/retronas/bin/retronas-munt-netmidi list-ports
/opt/retronas/bin/retronas-munt-netmidi client-info
/opt/retronas/bin/retronas-munt-netmidi test-note
```

## Protocol

Each UDP datagram is raw MIDI bytes. There is no handshake and no password.
This is the same format used by:

- [mt32-pi UDP MIDI](https://github.com/dwhinham/mt32-pi/wiki/Networking:-UDP-MIDI)
- `udpmidi` senders
- MiSTer MidiLink UDP mode
- host forwarders that take MPU-401 / UART MIDI from DOSBox-X or SoftMPU

SysEx reassembly (`SYSEX_REASSEMBLY="yes"`) joins an `F0` … `F7` message
split across packets from the same sender. Realtime bytes (`F8`–`FF`) pass
through immediately. An unfinished SysEx is dropped after
`SYSEX_TIMEOUT_MS` (default 2000).

If `mt32d` restarts, the daemon looks for the `MT-32` / `mt32d` ALSA client
again and restores the subscription.

RTP-MIDI (AppleMIDI) is not supported. UDP MIDI has no password, use it on
your own network only. With the firewalld zones the port is opened in the
`retronas-retro` zone only. That zone can contain more than one NIC or VLAN
when multi-NIC firewalld is configured.

## Client setup

### mt32-pi style clients and `udpmidi`

Point the client at the RetroNAS address, UDP port 1999.

```
# one middle-C note on channel 2
echo -ne '\x91\x3c\x40' | nc -u -w0 retronas 1999
```

`udpmidi` (or any sender that writes raw MIDI bytes to UDP) uses the same
host and port:

```
udpmidi --host retronas --port 1999
```

If your `udpmidi` build uses positional arguments, give it the RetroNAS
address and leave the port at 1999.

### MiSTer MidiLink

In `MidiLink.INI` set `UDP_SERVER` to the RetroNAS address and leave
`UDP_SERVER_PORT` at 1999. In the core OSD choose Connection: MIDI,
MidiLink: Remote, Type: UDP.

### DOSBox-X

DOSBox-X sends MIDI to a local device (`alsa`, `mt32`, `coremidi`, …) and
has no native raw-MIDI-over-UDP output. Use one of these:

1. On the DOSBox-X host, keep `mididevice=alsa` (or the host MIDI mapper)
   and run a small forwarder that reads that host MIDI port and sends the
   bytes to RetroNAS UDP 1999. The mt32-pi wiki has a `python3-rtmidi`
   example of this pattern.
2. Use USB or serial MIDI from the DOSBox-X machine into RetroNAS Munt,
   without this bridge.
3. Built-in `mididevice=mt32` in DOSBox-X uses local Munt on that host, not
   RetroNAS.

Example `dosbox-x.conf` fragment for a host that already has a MIDI
forwarder attached to an ALSA port named `foo`:

```
[midi]
mpu401=intelligent
mididevice=alsa
midiconfig=foo
```

The forwarder on that host then sends the same raw bytes mt32-pi expects.

### SoftMPU

SoftMPU normally talks to a real MPU-401 or a serial port:

```
SOFTMPU /MPU:330 /OUTPUT:COM1
```

On RetroNAS, serial SoftMPU is handled by the Munt module (`SERIAL_DEVICE`
in `munt.conf`). Use this Network-MIDI bridge when SoftMPU (or a helper
next to it) can emit **UDP MIDI** instead of serial:

1. Run SoftMPU on the DOS PC or DOSBox host as usual.
2. If the MIDI bytes leave that machine as serial, convert them on the
   host with a serial-to-UDP forwarder aimed at RetroNAS port 1999.
3. If your SoftMPU build or companion tool already speaks UDP MIDI, set
   the destination to the RetroNAS address and port 1999.

Keep SoftMPU at 38400 baud when you stay on serial. The UDP bridge itself
does not use a baud rate.

## Checks

```
systemctl status munt.service retronas-munt-netmidi.service
/opt/retronas/bin/retronas-munt-netmidi status
/opt/retronas/bin/retronas-munt-netmidi client-info
/opt/retronas/bin/retronas-munt-netmidi test-note
aconnect -l
```

`client-info` should show the `MT-32` client after Munt has started.
`test-note` sends channel 2 middle C over UDP to this machine.

## Settings

`/opt/retronas/etc/retronas-munt-netmidi.conf` is written once and not
overwritten. Defaults can also be set in `retronas_vars.yml`:

- `retronas_munt_netmidi_port` (default 1999)
- `retronas_munt_netmidi_bind` (default `0.0.0.0`)
- `retronas_munt_netmidi_sysex_reassembly` (default true)

Restart with *munt-netmidi > Start* after a change.

Tests: `tests/test-munt-netmidi.sh`. The dry-run path feeds real UDP MIDI
packets on loopback without a sound card or Roland ROMs.
