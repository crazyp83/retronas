#!/usr/bin/env python3
"""Offline converter tests for the RetroNAS save vault.

All images are tiny synthetic fixtures. No copyrighted game data is used.
"""
from __future__ import annotations

import importlib.machinery
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONVERT_PATH = Path(os.environ.get(
    "SAVE_VAULT_CONVERT",
    ROOT / "ansible" / "templates" / "install_save_vault" / "retronas-save-convert.py.j2",
))
FIXTURE_DIR = ROOT / "tests" / "fixtures" / "save_vault"


def load_convert():
    loader = importlib.machinery.SourceFileLoader("retronas_save_convert", str(CONVERT_PATH))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


cv = load_convert()


def write_fixtures(folder: Path) -> dict[str, Path]:
    folder.mkdir(parents=True, exist_ok=True)
    card = cv.make_ps1_card("BASLUS-00000TEST", b"RNTESTDATA")
    paths = {
        "mcr": folder / "card.mcr",
        "gme": folder / "card.gme",
        "vgs": folder / "card.vgs",
        "vmp": folder / "card.vmp",
        "mcx": folder / "card.mcx",
        "mcs": folder / "single.mcs",
        "psx": folder / "single.psx",
        "psv": folder / "single.psv",
        "psu": folder / "save.psu",
        "max": folder / "save.max",
        "cbs": folder / "save.cbs",
        "mpk": folder / "pak.mpk",
        "eep": folder / "cart.eep",
        "vms": folder / "save.vms",
        "vmi": folder / "save.vmi",
        "dci": folder / "save.dci",
        "vmu": folder / "card.vmu",
    }
    paths["mcr"].write_bytes(card)
    paths["gme"].write_bytes(cv.wrap_gme(card))
    paths["vgs"].write_bytes(cv.wrap_vgs(card))
    paths["vmp"].write_bytes(cv.wrap_vmp(card))
    paths["mcx"].write_bytes(cv.wrap_mcx(card))
    mcs = cv.make_mcs("BASLUS-00000TEST", b"SC" + b"RNTESTDATA")
    paths["mcs"].write_bytes(mcs)
    paths["psx"].write_bytes(cv.mcs_to_rawsave(mcs))
    paths["psv"].write_bytes(cv.wrap_psv_ps1(mcs))
    files = [("icon.sys", b"PS2D" + b"\x00" * 60), ("DATA.BIN", b"PS2SAVE")]
    paths["psu"].write_bytes(cv.write_psu("BASLUS-00000TEST", files))
    paths["max"].write_bytes(cv.write_max("BASLUS-00000TEST", files))
    paths["cbs"].write_bytes(cv.write_cbs("BASLUS-00000TEST", files, "TEST"))
    paths["mpk"].write_bytes(cv.make_n64_mpk())
    paths["eep"].write_bytes(cv.make_n64_eep())
    vms = cv.make_vms()
    paths["vms"].write_bytes(vms)
    paths["vmi"].write_bytes(cv.make_vmi(vms))
    paths["dci"].write_bytes(cv.make_dci(vms))
    paths["vmu"].write_bytes(cv.make_vmu(vms))
    (folder / "README.txt").write_text(
        "Synthetic save-vault fixtures. No copyrighted game data.\n",
        encoding="utf-8",
    )
    return paths


class SaveVaultConvertTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.fix = write_fixtures(Path(cls.tmp.name))
        write_fixtures(FIXTURE_DIR)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_ps1_raw_lists_synthetic_save(self):
        info = cv.detect_format(str(self.fix["mcr"]))
        self.assertEqual(info["format"], "ps1-raw")
        names = [row["name"] for row in info["saves"]]
        self.assertIn("BASLUS-00000TEST", names)

    def test_ps1_gme_vgs_roundtrip(self):
        raw = self.fix["mcr"].read_bytes()
        self.assertEqual(cv.unwrap_ps1_card(self.fix["gme"].read_bytes()), raw)
        self.assertEqual(cv.unwrap_ps1_card(self.fix["vgs"].read_bytes()), raw)
        self.assertEqual(cv.detect_format(str(self.fix["gme"]))["format"], "ps1-gme")
        self.assertEqual(cv.detect_format(str(self.fix["vgs"]))["format"], "ps1-vgs")

    def test_ps1_vmp_mcx_roundtrip(self):
        raw = self.fix["mcr"].read_bytes()
        self.assertEqual(cv.unwrap_ps1_card(self.fix["vmp"].read_bytes(), "vmp"), raw)
        self.assertEqual(cv.unwrap_ps1_card(self.fix["mcx"].read_bytes(), "mcx"), raw)

    def test_ps1_convert_gme_to_mcr(self):
        dest = Path(self.tmp.name) / "from-gme.mcr"
        result = cv.convert_file(str(self.fix["gme"]), str(dest), "gme", "mcr")
        self.assertEqual(dest.read_bytes(), self.fix["mcr"].read_bytes())
        self.assertEqual(result["bytes"], cv.PS1_CARD_SIZE)

    def test_ps1_single_save_roundtrip(self):
        mcs = self.fix["mcs"].read_bytes()
        raw = cv.convert_ps1_single(mcs, "mcs", "psx")
        back = cv.convert_ps1_single(raw, "psx", "mcs")
        self.assertEqual(back[cv.PS1_FRAME:], mcs[cv.PS1_FRAME:])
        psv = cv.convert_ps1_single(mcs, "mcs", "psv")
        restored = cv.convert_ps1_single(psv, "psv", "mcs")
        self.assertEqual(restored[cv.PS1_FRAME:], mcs[cv.PS1_FRAME:])

    def test_ps2_psu_max_cbs_roundtrip(self):
        psu = self.fix["psu"].read_bytes()
        parsed = cv.read_psu(psu)
        self.assertEqual(parsed["dirname"], "BASLUS-00000TEST")
        names = [row["name"] for row in parsed["files"]]
        self.assertEqual(names, ["icon.sys", "DATA.BIN"])
        as_max = cv.convert_ps2_save(psu, "psu", "max")
        as_cbs = cv.convert_ps2_save(psu, "psu", "cbs")
        back_from_max = cv.convert_ps2_save(as_max, "max", "psu")
        back_from_cbs = cv.convert_ps2_save(as_cbs, "cbs", "psu")
        self.assertEqual(cv.read_psu(back_from_max)["files"][1]["data"], b"PS2SAVE")
        self.assertEqual(cv.read_psu(back_from_cbs)["files"][1]["data"], b"PS2SAVE")

    def test_n64_and_dexdrive_header(self):
        mpk = self.fix["mpk"].read_bytes()
        self.assertEqual(len(mpk), cv.N64_MPK)
        wrapped = cv.convert_n64(mpk, "mpk", "mpk-dexdrive")
        self.assertEqual(len(wrapped), cv.N64_MPK + 64)
        self.assertEqual(cv.convert_n64(wrapped, "mpk-dexdrive", "mpk"), mpk)
        self.assertEqual(len(self.fix["eep"].read_bytes()), cv.N64_EEP_SMALL)
        self.assertEqual(cv.detect_format(str(self.fix["eep"]))["format"], "n64-eep")

    def test_dreamcast_vmi_vms_dci(self):
        vms = self.fix["vms"].read_bytes()
        self.assertEqual(len(self.fix["vmi"].read_bytes()), cv.VMI_SIZE)
        restored = cv.dci_to_vms(self.fix["dci"].read_bytes())
        self.assertTrue(restored.startswith(vms[:16]))
        files = cv.list_vmu_files(self.fix["vmu"].read_bytes())
        self.assertEqual(files[0]["name"], "TESTSAVE")

    def test_formats_include_niche_wrappers(self):
        ids = {row["id"] for row in cv.FORMAT_CATALOG}
        for needed in ("ps1-gme", "ps1-vmp", "ps1-mcx", "ps2-sps", "n64-sra",
                       "dc-dci", "gc-gci", "saturn-bkr"):
            self.assertIn(needed, ids)

    def test_identify_stays_local_without_ai(self):
        info = cv.local_identify(str(self.fix["mcr"]))
        self.assertEqual(info["source"], "local")
        self.assertIn("BASLUS-00000TEST", info["titles"])


if __name__ == "__main__":
    unittest.main()
