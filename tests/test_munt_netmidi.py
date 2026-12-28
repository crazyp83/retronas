#!/usr/bin/env python3
"""Offline unit tests for the Munt UDP Network-MIDI parser and forwarder."""

from __future__ import print_function

import importlib.machinery
import importlib.util
import os
import sys
import unittest


def load_bridge(path):
    loader = importlib.machinery.SourceFileLoader("munt_netmidi_bridge", path)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


BRIDGE_PATH = os.environ.get("MUNT_NETMIDI_BRIDGE")
if not BRIDGE_PATH:
    sys.stderr.write("MUNT_NETMIDI_BRIDGE is not set\n")
    sys.exit(2)

bridge_mod = load_bridge(BRIDGE_PATH)


class ParserTests(unittest.TestCase):
    def test_note_on_off(self):
        parser = bridge_mod.MidiParser(True)
        self.assertEqual(parser.feed(bytes([0x91, 0x3C, 0x40])), [bytes([0x91, 0x3C, 0x40])])
        self.assertEqual(parser.feed(bytes([0x81, 0x3C, 0x40])), [bytes([0x81, 0x3C, 0x40])])

    def test_running_status(self):
        parser = bridge_mod.MidiParser(True)
        first = parser.feed(bytes([0x90, 0x3C, 0x40]))
        second = parser.feed(bytes([0x3E, 0x40]))
        self.assertEqual(first, [bytes([0x90, 0x3C, 0x40])])
        self.assertEqual(second, [bytes([0x90, 0x3E, 0x40])])

    def test_program_change_two_bytes(self):
        parser = bridge_mod.MidiParser(True)
        self.assertEqual(parser.feed(bytes([0xC0, 0x10])), [bytes([0xC0, 0x10])])

    def test_realtime_passthrough(self):
        parser = bridge_mod.MidiParser(True)
        self.assertEqual(parser.feed(bytes([0xF8])), [bytes([0xF8])])

    def test_sysex_single_packet(self):
        parser = bridge_mod.MidiParser(True)
        msg = bytes([0xF0, 0x41, 0x10, 0x16, 0x12, 0xF7])
        self.assertEqual(parser.feed(msg), [msg])
        self.assertFalse(parser.in_sysex)

    def test_sysex_split_across_packets(self):
        parser = bridge_mod.MidiParser(True)
        self.assertEqual(parser.feed(bytes([0xF0, 0x41, 0x10])), [])
        self.assertTrue(parser.in_sysex)
        self.assertEqual(
            parser.feed(bytes([0x16, 0x12, 0xF7])),
            [bytes([0xF0, 0x41, 0x10, 0x16, 0x12, 0xF7])],
        )
        self.assertFalse(parser.in_sysex)

    def test_realtime_during_sysex(self):
        parser = bridge_mod.MidiParser(True)
        self.assertEqual(parser.feed(bytes([0xF0, 0x41])), [])
        self.assertEqual(parser.feed(bytes([0xF8])), [bytes([0xF8])])
        self.assertTrue(parser.in_sysex)
        self.assertEqual(parser.feed(bytes([0x12, 0xF7])), [bytes([0xF0, 0x41, 0x12, 0xF7])])

    def test_reassembly_off_forwards_raw_datagram(self):
        parser = bridge_mod.MidiParser(False)
        chunk = bytes([0xF0, 0x41, 0x10])
        self.assertEqual(parser.feed(chunk), [chunk])

    def test_sysex_timeout(self):
        parser = bridge_mod.MidiParser(True)
        parser.feed(bytes([0xF0, 0x41]))
        parser.sysex_started_ms = 1000
        self.assertTrue(parser.expire_sysex(2000, now=3000))
        self.assertFalse(parser.in_sysex)


class BridgeForwardTests(unittest.TestCase):
    def test_forwards_complete_messages_to_mock_sink(self):
        sink = bridge_mod.RecordingSink()
        bridge = bridge_mod.NetMidiBridge(sink, sysex_reassembly=True)
        bridge.handle_datagram(bytes([0x91, 0x3C, 0x40]), ("127.0.0.1", 40000))
        self.assertEqual(sink.messages, [bytes([0x91, 0x3C, 0x40])])
        self.assertEqual(bridge.delivered, 1)

    def test_sysex_reassembly_then_forward(self):
        sink = bridge_mod.RecordingSink()
        bridge = bridge_mod.NetMidiBridge(sink, sysex_reassembly=True)
        sender = ("192.0.2.10", 1999)
        self.assertEqual(bridge.handle_datagram(bytes([0xF0, 0x41, 0x10]), sender), [])
        self.assertEqual(sink.messages, [])
        messages = bridge.handle_datagram(bytes([0x16, 0x12, 0xF7]), sender)
        self.assertEqual(messages, [bytes([0xF0, 0x41, 0x10, 0x16, 0x12, 0xF7])])
        self.assertEqual(sink.messages, [bytes([0xF0, 0x41, 0x10, 0x16, 0x12, 0xF7])])

    def test_senders_do_not_share_sysex_state(self):
        sink = bridge_mod.RecordingSink()
        bridge = bridge_mod.NetMidiBridge(sink, sysex_reassembly=True)
        bridge.handle_datagram(bytes([0xF0, 0x41]), ("192.0.2.10", 1000))
        bridge.handle_datagram(bytes([0xF0, 0x43]), ("192.0.2.11", 1000))
        bridge.handle_datagram(bytes([0x10, 0xF7]), ("192.0.2.10", 1000))
        bridge.handle_datagram(bytes([0x12, 0xF7]), ("192.0.2.11", 1000))
        self.assertEqual(
            sink.messages,
            [bytes([0xF0, 0x41, 0x10, 0xF7]), bytes([0xF0, 0x43, 0x12, 0xF7])],
        )

    def test_mock_reconnect_flag(self):
        sink = bridge_mod.RecordingSink()
        self.assertTrue(sink.ensure_connected())
        info = sink.client_info()
        self.assertEqual(info["backend"], "mock")
        self.assertTrue(info["connected"])


class ConfigTests(unittest.TestCase):
    def test_load_config_file(self):
        path = os.environ.get("MUNT_NETMIDI_CONF")
        self.assertTrue(path and os.path.isfile(path), path)
        old = dict(os.environ)
        try:
            bridge_mod.load_config_file(path)
            self.assertEqual(os.environ.get("UDP_PORT"), "1999")
            self.assertEqual(os.environ.get("UDP_BIND"), "0.0.0.0")
            self.assertEqual(os.environ.get("SYSEX_REASSEMBLY"), "yes")
        finally:
            os.environ.clear()
            os.environ.update(old)


if __name__ == "__main__":
    unittest.main(verbosity=2)
