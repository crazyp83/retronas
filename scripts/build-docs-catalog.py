#!/usr/bin/env python3
"""Build docs/modules.json from config/menu/install.json.

Zero third-party dependencies. The GitHub Pages catalog loads the generated
JSON; this script is the single source of truth for module count and fields.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MENU = REPO_ROOT / "config" / "menu" / "install.json"
DEFAULT_OUT = REPO_ROOT / "docs" / "modules.json"

# Explicit categories for well-known modules. Remaining items fall through
# keyword rules, then "Tools & Utilities".
CATEGORY_BY_ID = {
    "samba": "File Sharing",
    "archive_org": "File Sharing",
    "nfs": "File Sharing",
    "proftpd": "File Sharing",
    "tftpd-hpa": "File Sharing",
    "netatalk4": "File Sharing",
    "openssh": "File Sharing",
    "wsdd2": "File Sharing",
    "smb_afp_interop": "File Sharing",
    "smbmounter": "File Sharing",
    "analoguepocket-cifs": "FPGA & Frontends",
    "batocera-cifs": "FPGA & Frontends",
    "emudeck-cifs": "FPGA & Frontends",
    "emuelec-cifs": "FPGA & Frontends",
    "mister_cifs": "FPGA & Frontends",
    "mister-organize": "FPGA & Frontends",
    "mister_autosync": "FPGA & Frontends",
    "recalbox-cifs": "FPGA & Frontends",
    "replayos_cifs": "FPGA & Frontends",
    "retroarch-cifs": "FPGA & Frontends",
    "retrodeck-cifs": "FPGA & Frontends",
    "romm_cifs": "ROM Management",
    "computers_romm": "ROM Management",
    "save_vault": "Consoles",
    "romimport": "ROM Management",
    "skyscraper": "ROM Management",
    "sabretools": "ROM Management",
    "flashcart_packs": "ROM Management",
    "emulatorjs": "ROM Management",
    "ucon64": "ROM Management",
    "redumper": "ROM Management",
    "disc-image-creator": "ROM Management",
    "mac_updates": "Update Hubs",
    "legacy_winupdate": "Update Hubs",
    "legacy_os_updates": "Update Hubs",
    "install_hub": "Install Media & NetBoot",
    "pxe": "Install Media & NetBoot",
    "macos9_netboot": "Install Media & NetBoot",
    "apple2_netboot": "Install Media & NetBoot",
    "c64_netboot": "Install Media & NetBoot",
    "workstation_netboot": "Install Media & NetBoot",
    "arcade_netboot": "Install Media & NetBoot",
    "next_pdp11": "Install Media & NetBoot",
    "netn00t": "Install Media & NetBoot",
    "beigeboot": "Install Media & NetBoot",
    "landisc": "Install Media & NetBoot",
    "piscsi": "Install Media & NetBoot",
    "webproxy_hub": "Web & Proxies",
    "macproxy_classic": "Web & Proxies",
    "waybackproxy": "Web & Proxies",
    "webone": "Web & Proxies",
    "wrp": "Web & Proxies",
    "browservice": "Web & Proxies",
    "nginx": "Web & Proxies",
    "lighttpd": "Web & Proxies",
    "dos_fat_image": "DOS & Windows",
    "dos_startup": "DOS & Windows",
    "dos_xfs": "DOS & Windows",
    "etherdfs": "DOS & Windows",
    "ethflopd": "DOS & Windows",
    "mtcp-netdrive": "DOS & Windows",
    "netmount": "DOS & Windows",
    "mars-nwe": "DOS & Windows",
    "ipxbox": "DOS & Windows",
    "plip": "DOS & Windows",
    "serial_mouse": "DOS & Windows",
    "xbox": "DOS & Windows",
    "xbox360": "DOS & Windows",
    "xbox360_netiso": "DOS & Windows",
    "xbox_stellar_netiso": "DOS & Windows",
    "xboxmanager": "DOS & Windows",
    "resfork": "Apple & Macintosh",
    "adtpro": "Apple & Macintosh",
    "apfs-fuse": "Apple & Macintosh",
    "hfsutils": "Apple & Macintosh",
    "sit": "Apple & Macintosh",
    "appletalk_print": "Apple & Macintosh",
    "timelord-macip": "Apple & Macintosh",
    "tashtalk-router": "Apple & Macintosh",
    "retrobridgebbs": "Apple & Macintosh",
    "meatloaf": "Classic Computers",
    "cbm_tape": "Classic Computers",
    "msx_net": "Classic Computers",
    "drivewire": "Classic Computers",
    "econet_aun": "Classic Computers",
    "amiga_net": "Classic Computers",
    "jp_disk_bridge": "Classic Computers",
    "affstools": "Classic Computers",
    "amitools": "Classic Computers",
    "pi1541": "Classic Computers",
    "assembly64": "Classic Computers",
    "tnfs": "Classic Computers",
    "sidecart": "Classic Computers",
    "nabu": "Classic Computers",
    "3ds_qr": "Consoles",
    "3ds_ciaserver": "Consoles",
    "vita_pkgj": "Consoles",
    "switch_nut": "Consoles",
    "ps3_pkg": "Consoles",
    "fpkgi": "Consoles",
    "ps2_openps2loader": "Consoles",
    "ps2_udpbd": "Consoles",
    "ps2_opl_art": "Consoles",
    "gamecube_swiss": "Consoles",
    "fsp": "Consoles",
    "cue2pops": "Consoles",
    "hdldump": "Consoles",
    "pfsshell": "Consoles",
    "extract-xiso": "Consoles",
    "hbstorecdn": "Consoles",
    "dreampi": "Consoles",
    "dreamcast_bba": "Consoles",
    "netlink": "Consoles",
    "flippydrive": "Consoles",
    "dexdrive": "Consoles",
    "vanilla_wiiu": "Consoles",
    "wfc_pi": "Consoles",
    "nintendo_community_servers": "Consoles",
    "segacd_transfer": "Consoles",
    "xlinkkai": "Consoles",
    "usb_cdrom": "Storage & Hardware",
    "floppy_manager": "Storage & Hardware",
    "iscsi_target": "Storage & Hardware",
    "console_storage_presets": "Storage & Hardware",
    "mergerfs": "Storage & Hardware",
    "nvmeof": "Storage & Hardware",
    "open_iscsi": "Storage & Hardware",
    "nbd-client": "Storage & Hardware",
    "seaweedfs": "Storage & Hardware",
    "linux_gadgets": "Storage & Hardware",
    "printing": "Network Services",
    "ntp": "Network Services",
    "munt": "Network Services",
    "munt_netmidi": "Network Services",
    "dialin-ppp": "Network Services",
    "tcpser": "Network Services",
    "dreamcast": "Network Services",
    "retro_irc": "Network Services",
    "retro_usenet": "Network Services",
    "aol_p3ol": "Network Services",
    "open-oscar-server": "Network Services",
    "mysticbbs": "Network Services",
    "fidonet": "Network Services",
    "pygopherd": "Network Services",
    "web_exploits": "Network Services",
    "ai_lookup": "Network Services",
    "firewalld": "Network Services",
    "cockpit": "Network Services",
    "retronas_api": "Network Services",
}

KEYWORD_RULES = (
    ("Update Hubs", ("update", "winupdate", "software update")),
    ("Install Media & NetBoot", ("netboot", "pxe", "bootp", "netboot", "ipxe")),
    ("Web & Proxies", ("proxy", "wpad", "pac", "browser")),
    ("Apple & Macintosh", ("mac", "apple", "afp", "appletalk", "hfs", "classic mac")),
    ("DOS & Windows", ("dos", "windows", "win9", "etherdfs", "netmount")),
    ("Classic Computers", ("amiga", "c64", "commodore", "msx", "acorn", "coco", "atari", "bbc")),
    ("Consoles", ("playstation", "ps2", "ps3", "ps4", "xbox", "nintendo", "sega", "gamecube", "wii", "switch", "vita", "3ds")),
    ("ROM Management", ("rom", "dat", "scraper", "flash-cart", "flashcart")),
    ("FPGA & Frontends", ("mister", "cifs", "batocera", "recalbox", "retroarch", "replayos")),
    ("File Sharing", ("samba", "nfs", "ftp", "smb", "cifs", "ssh", "file sharing")),
    ("Storage & Hardware", ("disk", "iscsi", "floppy", "usb", "nvme", "storage")),
    ("Network Services", ("dial", "modem", "irc", "bbs", "nntp", "midi", "print")),
)

SKIP_TITLES = {"back"}


def repo_paths() -> tuple[Path, Path]:
    return DEFAULT_MENU, DEFAULT_OUT


def load_menu(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as handle:
        payload = json.load(handle)
    items = payload.get("menu", {}).get("items")
    if not isinstance(items, list):
        raise SystemExit(f"{path} is missing menu.items")
    return items


def module_id(item: dict) -> str:
    ident = (item.get("id") or "").strip()
    if ident:
        return ident
    command = (item.get("command") or "").strip()
    if command:
        return command
    title = (item.get("title") or "").strip().lower().replace(" ", "-")
    return title or f"module-{item.get('index', 'unknown')}"


def classify(item: dict) -> str:
    ident = module_id(item)
    if ident in CATEGORY_BY_ID:
        return CATEGORY_BY_ID[ident]
    haystack = " ".join(
        str(item.get(key) or "") for key in ("id", "title", "description", "command")
    ).lower()
    for category, needles in KEYWORD_RULES:
        if any(needle in haystack for needle in needles):
            return category
    return "Tools & Utilities"


def is_module(item: dict) -> bool:
    title = (item.get("title") or "").strip().lower()
    if title in SKIP_TITLES:
        return False
    if (item.get("command") or "").strip() == "EXIT_OK":
        return False
    return True


def build_catalog(items: list[dict]) -> dict:
    modules = []
    for item in items:
        if not is_module(item):
            continue
        ident = module_id(item)
        category = classify(item)
        title = (item.get("title") or ident).strip()
        description = (item.get("description") or "").strip()
        modules.append(
            {
                "index": str(item.get("index") or ""),
                "id": ident,
                "title": title,
                "description": description,
                "type": str(item.get("type") or ""),
                "group": str(item.get("group") or ""),
                "command": str(item.get("command") or ""),
                "category": category,
                "keywords": " ".join(
                    part for part in (ident, title, description, category) if part
                ).lower(),
            }
        )
    categories = sorted({module["category"] for module in modules})
    return {
        "generated_from": "config/menu/install.json",
        "repository": "https://github.com/crazyp83/retronas",
        "branch": "testing",
        "count": len(modules),
        "categories": categories,
        "modules": modules,
    }


def write_catalog(catalog: dict, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(catalog, indent=2, ensure_ascii=False) + "\n"
    path.write_text(text, encoding="utf-8")


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--menu", type=Path, default=DEFAULT_MENU)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUT)
    parser.add_argument(
        "--check",
        action="store_true",
        help="Build in memory and print the module count without writing.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    items = load_menu(args.menu)
    catalog = build_catalog(items)
    expected = sum(1 for item in items if is_module(item))
    if catalog["count"] != expected:
        print(
            f"catalog count {catalog['count']} != installable menu items {expected}",
            file=sys.stderr,
        )
        return 1
    if args.check:
        print(catalog["count"])
        return 0
    write_catalog(catalog, args.output)
    print(f"Wrote {catalog['count']} modules to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
