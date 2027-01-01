#!/bin/bash


_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh
export ANDCFG=${ANDIR}/retronas_vars.yml.default

# check for CR on last line
if ! tail -n1 ${ANDCFG} | egrep -l $'\r'\$
then
  sed -i -e '$a\' ${ANCFG}
fi

update_config() {
  local CHECK=$1
  local MATCH=$2
  local FORCE=$3
  local FVAL=$4

  if [ -z "${CHECK}" ]
  then
    if ! awk "/^${MATCH}/" ${ANCFG} &>/dev/null
    then
      # look up defaults
      if awk "/^${MATCH}/" ${ANDCFG} &>/dev/null
      then
        VALUE=$(awk "/^${MATCH}:/{gsub(/\"/,\"\");print \$2}" ${ANDCFG} )
        echo "${MATCH}: \"${VALUE}\"" >> ${ANCFG}
      else
        echo "Failed to match on $MATCH the default config may be broken"
        exit 1
      fi
    else
      if [ $FORCE -ne 0 ]
      then
        sed -i "s/${MATCH}:.*/${MATCH}: \"${FVAL}\"/" ${ANCFG}
      fi
    fi
  fi
}

ETH_DEV=$(ip -4 -br a | awk '/^e[nt]/{sub(/@.*/, "", $1); print $1}' | head -n1)
[ ! -z $ETH_DEV ] && ETH_IP=$(ip -4 -br a show dev $ETH_DEV | awk '!/127/{sub(/\/[0-9].+$/, ""); print $3}' | head -n1)
WL_DEV=$(ip -4 -br a | awk '/^wl/{sub(/@.*/, "", $1); print $1}' | head -n1)
[ ! -z $WL_DEV ] && WL_IP=$(ip -4 -br a show dev $WL_DEV | awk '!/127/{sub(/\/[0-9].+$/, ""); print $3}' | head -n1)

#########################################################################################################
#            |CHECK                  |MATCH                                      |FORCE    |VALUE
update_config "${OLDRNGROUP}"         "retronas_group"                            1        "${OLDRNUSER}"
# 2024-05-31 - networking
update_config "${OLDRETROIF}"         "retronas_net_retro_interface"              0
update_config "${OLDMODERNIF}"        "retronas_net_modern_interface"             0
update_config "${OLDRETRODHCP}"       "retronas_net_retro_dhcprange"              0
update_config "${OLDRETROROUTER}"     "retronas_net_retro_router"                 0
update_config "${OLDRETRONTP}"        "retronas_net_retro_ntp"                    0
update_config "${OLDRETROIP}"         "retronas_net_retro_ip"                     0
update_config "${OLDRETROSUBNET}"     "retronas_net_retro_subnet"                 0
update_config "${OLDRETRODNS}"        "retronas_net_retro_dns"                    0
update_config "${OLDUPDNS1}"          "retronas_net_upstream_dns1"                0
update_config "${OLDUPDNS2}"          "retronas_net_upstream_dns2"                0
update_config "${OLDWIFIINT}"         "retronas_net_wifi_interface"               0
update_config "${OLDWIFISSID}"        "retronas_net_wifi_ssid"                    0
update_config "${OLDWIFICHANNEL}"     "retronas_net_wifi_channel"                 0
update_config "${OLDWIFIHWMODE}"      "retronas_net_wifi_hwmode"                  0
update_config "${OLDWIFICC}"          "retronas_net_wifi_countrycode"             0
update_config "${OLDWIFIIP}"          "retronas_net_wifi_ip"                      0
update_config "${OLDWIFISUBNET}"      "retronas_net_wifi_subnet"                  0
update_config "${OLDWIFIDHCP}"        "retronas_net_wifi_dhcprange"               0
update_config "${OLDWIFIROUTER}"      "retronas_net_wifi_router"                  0
update_config "${OLDWIFINTP}"         "retronas_net_wifi_ntp"                     0
update_config "${OLDWIFIDNS}"         "retronas_net_wifi_dns"                     0
# 2024-06-10
update_config "${OLDW3DSQRIP}"        "retronas_net_3dsqr_interface"              0
# multi-NIC / VLAN firewalld zones, the list values have to be copied as they are (update_config would quote them)
update_config_literal() {
  local MATCH=$1
  if ! grep -q "^${MATCH}:" ${ANCFG}
  then
    if grep -q "^${MATCH}:" ${ANDCFG}
    then
      grep "^${MATCH}:" ${ANDCFG} >> ${ANCFG}
    else
      echo "Failed to match on $MATCH the default config may be broken"
      exit 1
    fi
  fi
}
update_config_literal "retronas_net_retro_interfaces"
update_config_literal "retronas_net_modern_interfaces"
update_config_literal "retronas_net_mgmt_interfaces"
update_config_literal "retronas_net_mgmt_exclusive"
# Netatalk 4 AppleTalk / Chooser zone / UniFi VLANs (copy the default lines as they are)
update_config_literal "retronas_appletalk_zone"
update_config_literal "retronas_appletalk_interface"
update_config_literal "retronas_appletalk_seed"
update_config_literal "retronas_appletalk_net_start"
update_config_literal "retronas_appletalk_net_end"
update_config_literal "retronas_appletalk_node"
update_config_literal "retronas_appletalk_vlans"
update_config_literal "retronas_appletalk_aurp"
# AppleTalk Print Server / papd (copy the default lines as they are)
update_config_literal "retronas_papd_cupsautoadd"
update_config_literal "retronas_papd_zone"
update_config_literal "retronas_papd_nbp_type"
update_config_literal "retronas_papd_operator"
update_config_literal "retronas_papd_ppd"
update_config_literal "retronas_papd_printers"

# TimeLord / Tardis and MacIP Gateway (copy the default lines as they are)
update_config_literal "retronas_timelord_enable"
update_config_literal "retronas_timelord_localtime"
update_config_literal "retronas_timelord_nbp_name"
update_config_literal "retronas_macip_enable"
update_config_literal "retronas_macip_network"
update_config_literal "retronas_macip_netmask"
update_config_literal "retronas_macip_nameserver"
update_config_literal "retronas_macip_zone"
update_config_literal "retronas_macip_nat"
update_config_literal "retronas_macip_interface"

# TashTalk & TashRouter LocalTalk Bridge (copy the default lines as they are)
update_config_literal "retronas_tashtalk_install_path"
update_config_literal "retronas_tashtalk_serial"
update_config_literal "retronas_tashtalk_zone"
update_config_literal "retronas_tashtalk_interface"
update_config_literal "retronas_tashtalk_enable_tashtalk"
update_config_literal "retronas_tashtalk_enable_ltoudp"
update_config_literal "retronas_tashtalk_enable_ethertalk"
update_config_literal "retronas_tashtalk_ltoudp_port"
update_config_literal "retronas_tashtalk_net_start"
update_config_literal "retronas_tashtalk_net_end"
update_config_literal "retronas_tashtalk_macvtap"

# Samba + Netatalk shared-folder interop preset
update_config_literal "retronas_smb_afp_interop"
update_config_literal "retronas_smb_afp_path"
update_config_literal "retronas_smb_afp_ea"
update_config_literal "retronas_smb_afp_allow_ea_convert"

# BeigeBoot Share & Discovery
update_config_literal "retronas_beigeboot_path"
update_config_literal "retronas_beigeboot_guest"

# Shared AI lookup (SearXNG + LiteLLM)
update_config_literal "retronas_ai_lookup_enabled"
update_config_literal "retronas_ai_lookup_mode"
update_config_literal "retronas_ai_lookup_env"
update_config_literal "retronas_ai_lookup_dir"
update_config_literal "retronas_ai_lookup_searxng_url"
update_config_literal "retronas_ai_lookup_llm_url"
update_config_literal "retronas_ai_lookup_llm_api_key"
update_config_literal "retronas_ai_lookup_llm_model"
update_config_literal "retronas_ai_lookup_upstream_api_key"
update_config_literal "retronas_ai_lookup_upstream_api_base"
update_config_literal "retronas_ai_lookup_searxng_port"
update_config_literal "retronas_ai_lookup_llm_port"
update_config_literal "retronas_ai_lookup_searxng_image"
update_config_literal "retronas_ai_lookup_litellm_image"

# GameCube Swiss Network Share & Boot
update_config_literal "retronas_gamecube_swiss_share"
update_config_literal "retronas_gamecube_swiss_path"
update_config_literal "retronas_gamecube_swiss_roms"
update_config_literal "retronas_gamecube_swiss_guest"
update_config_literal "retronas_gamecube_swiss_http_enable"
update_config_literal "retronas_gamecube_swiss_http_host"
update_config_literal "retronas_gamecube_swiss_http_port"
update_config_literal "retronas_gamecube_swiss_fsp_enable"
update_config_literal "retronas_gamecube_swiss_fsp_port"

# ResFork Classic Mac resource forks and Type/Creator
update_config_literal "retronas_resfork_version"
update_config_literal "retronas_resfork_port"
update_config_literal "retronas_resfork_backend"
update_config_literal "retronas_resfork_build_from_source"
update_config_literal "retronas_resfork_auto_fix_tc"
update_config_literal "retronas_resfork_poll_interval"
update_config_literal "retronas_resfork_path"
update_config_literal "retronas_resfork_watch"
update_config_literal "retronas_resfork_mdns"
update_config_literal "retronas_resfork_mdns_name"
update_config_literal "retronas_resfork_max_upload_mb"
update_config_literal "retronas_resfork_allow_private_fetch"
# mergerfs storage pool
update_config_literal "retronas_mergerfs_branches"
update_config_literal "retronas_mergerfs_mountpoint"
update_config_literal "retronas_mergerfs_create_policy"
update_config_literal "retronas_mergerfs_minfreespace"
update_config_literal "retronas_mergerfs_ignorepponrename"
update_config_literal "retronas_mergerfs_cache_files"
update_config_literal "retronas_mergerfs_dropcacheonclose"
update_config_literal "retronas_mergerfs_allow_other"
update_config_literal "retronas_mergerfs_persist"
update_config_literal "retronas_mergerfs_allow_retronas_path"
update_config_literal "retronas_mergerfs_fsname"
# Flash-Cart Packs
update_config_literal "retronas_flashcart_path"
update_config_literal "retronas_flashcart_roms"
# AOL P3OL revival server
update_config_literal "retronas_aol_p3ol_runtime"
update_config_literal "retronas_aol_p3ol_host"
update_config_literal "retronas_aol_p3ol_port"
update_config_literal "retronas_aol_p3ol_guest"
update_config_literal "retronas_aol_p3ol_data_dir"
update_config_literal "retronas_aol_p3ol_conf_dir"
update_config_literal "retronas_aol_p3ol_image"
update_config_literal "retronas_aol_p3ol_network_mode"
# Local web-exploit host
update_config_literal "retronas_web_exploits_host"
update_config_literal "retronas_web_exploits_port"
update_config_literal "retronas_web_exploits_path"
# Local Usenet / NNTP (WendzelNNTPd)
update_config_literal "retronas_retro_usenet_port"
update_config_literal "retronas_retro_usenet_bind"
update_config_literal "retronas_retro_usenet_welcome"
update_config_literal "retronas_retro_usenet_auth"
# Web Proxy Hub
update_config_literal "retronas_webproxy_hub_host"
update_config_literal "retronas_webproxy_hub_port"
update_config_literal "retronas_webproxy_hub_advertise"
update_config_literal "retronas_webproxy_hub_default"
update_config_literal "retronas_webproxy_hub_switch"
update_config_literal "retronas_webproxy_wpad_port80"
# Sega CD / Mega-CD Transfer Suite
update_config_literal "retronas_segacd_transfer_path"
update_config_literal "retronas_segacd_transfer_guest"
update_config_literal "retronas_segacd_transfer_serial_device"
update_config_literal "retronas_segacd_transfer_baud"
# WFC-pi Nintendo WFC revival access point
update_config_literal "retronas_wfc_wifi_iface"
update_config_literal "retronas_wfc_ssid"
update_config_literal "retronas_wfc_channel"
update_config_literal "retronas_wfc_country"
update_config_literal "retronas_wfc_hwmode"
update_config_literal "retronas_wfc_security"
update_config_literal "retronas_wfc_wep_key"
update_config_literal "retronas_wfc_ip"
update_config_literal "retronas_wfc_prefix"
update_config_literal "retronas_wfc_dhcp_start"
update_config_literal "retronas_wfc_dhcp_end"
update_config_literal "retronas_wfc_dns_primary"
update_config_literal "retronas_wfc_dns_secondary"
update_config_literal "retronas_wfc_mac_filter"
update_config_literal "retronas_wfc_isolate"

# DOS XFS 1.91 NFSv2 client helper
update_config_literal "retronas_dos_xfs_path"
update_config_literal "retronas_dos_xfs_export"
update_config_literal "retronas_dos_xfs_server_ip"
update_config_literal "retronas_dos_xfs_netmask"
update_config_literal "retronas_dos_xfs_gateway"
update_config_literal "retronas_dos_xfs_client_ip"
update_config_literal "retronas_dos_xfs_drive"
update_config_literal "retronas_dos_xfs_server_name"
update_config_literal "retronas_dos_xfs_client_name"
update_config_literal "retronas_dos_xfs_packet_int"

# RetroBridgeBBS Classic Mac serial / telnet file downloader
update_config_literal "retronas_retrobridgebbs_path"
update_config_literal "retronas_retrobridgebbs_serial_enabled"
update_config_literal "retronas_retrobridgebbs_serial_device"
update_config_literal "retronas_retrobridgebbs_serial_baud"
update_config_literal "retronas_retrobridgebbs_telnet_enabled"
update_config_literal "retronas_retrobridgebbs_telnet_host"
update_config_literal "retronas_retrobridgebbs_telnet_port"
update_config_literal "retronas_retrobridgebbs_default_protocol"

# PLIP (IP over Parallel Port)
update_config_literal "retronas_plip_local_ip"
update_config_literal "retronas_plip_peer_ip"
update_config_literal "retronas_plip_prefix"
update_config_literal "retronas_plip_iface"
update_config_literal "retronas_plip_parport"
update_config_literal "retronas_plip_nat"

# Universal Legacy OS Update & Package Hub
update_config_literal "retronas_legacy_os_updates_path"
update_config_literal "retronas_legacy_os_updates_host"
update_config_literal "retronas_legacy_os_updates_port"
update_config_literal "retronas_legacy_os_updates_storage_mode"
update_config_literal "retronas_legacy_os_updates_max_cache_mb"
update_config_literal "retronas_legacy_os_updates_conf"
update_config_literal "retronas_legacy_os_updates_sources"
update_config_literal "retronas_legacy_os_updates_catalog"

# Install Media & Hardware/VM Optimizer Hub
update_config_literal "retronas_install_hub_path"
update_config_literal "retronas_install_hub_http_enable"
update_config_literal "retronas_install_hub_http_host"
update_config_literal "retronas_install_hub_http_port"
update_config_literal "retronas_install_hub_mode"
update_config_literal "retronas_install_hub_max_cache_mb"
update_config_literal "retronas_install_hub_guest"
update_config_literal "retronas_install_hub_server_ip"
update_config_literal "retronas_install_hub_share"
update_config_literal "retronas_install_hub_landisc_http_port"
update_config_literal "retronas_install_hub_landisc_telnet_port"
update_config_literal "retronas_install_hub_landisc_iscsi_port"
update_config_literal "retronas_install_hub_landisc_netdrive_port"

# Classic Mac and legacy macOS Software Update server
update_config_literal "retronas_mac_updates_host"
update_config_literal "retronas_mac_updates_port"
update_config_literal "retronas_mac_updates_path"
update_config_literal "retronas_mac_updates_advertise"
update_config_literal "retronas_mac_updates_afp_share"
update_config_literal "retronas_mac_updates_port80"
update_config_literal "retronas_mac_updates_storage_mode"
update_config_literal "retronas_mac_updates_max_cache_mb"

# Legacy Windows Update Mirror
update_config_literal "retronas_win_updates_host"
update_config_literal "retronas_win_updates_port"
update_config_literal "retronas_win_updates_path"
update_config_literal "retronas_win_updates_advertise"
update_config_literal "retronas_win_updates_guest"
update_config_literal "retronas_win_updates_sources"
update_config_literal "retronas_win_updates_storage"
update_config_literal "retronas_win_updates_max_cache_mb"

# Meatloaf HTTP Disk Server
update_config_literal "retronas_meatloaf_host"
update_config_literal "retronas_meatloaf_port"
update_config_literal "retronas_meatloaf_path"
update_config_literal "retronas_meatloaf_enable"

# C64/128 network-boot and drive servers
update_config_literal "retronas_c64_netboot_path"
update_config_literal "retronas_c64_tftp_port"
update_config_literal "retronas_c64_tftp_bind"
update_config_literal "retronas_c64_udpslave_port"
update_config_literal "retronas_c64_udpslave_bind"
update_config_literal "retronas_c64_chat64_port"
update_config_literal "retronas_c64_chat64_bind"
update_config_literal "retronas_c64_default_boot"

# CBM Tape Pi and cassette audio tools
update_config_literal "retronas_cbm_tape_commodore_path"
update_config_literal "retronas_cbm_tape_cassette_path"
update_config_literal "retronas_cbm_tape_web_enable"
update_config_literal "retronas_cbm_tape_web_host"
update_config_literal "retronas_cbm_tape_web_port"
update_config_literal "retronas_cbm_tape_alsa_device"
update_config_literal "retronas_cbm_tape_gpio_enable"
update_config_literal "retronas_cbm_tape_gpio_read"
update_config_literal "retronas_cbm_tape_gpio_write"
update_config_literal "retronas_cbm_tape_gpio_sense"
update_config_literal "retronas_cbm_tape_gpio_motor"
update_config_literal "retronas_cbm_tape_motor_asserted"
update_config_literal "retronas_cbm_tape_gpio_selected"

# MSX GR8NET & MSXPi
update_config_literal "retronas_msx_net_path"
update_config_literal "retronas_msx_net_http_enable"
update_config_literal "retronas_msx_net_http_host"
update_config_literal "retronas_msx_net_http_port"
update_config_literal "retronas_msx_net_ftp_enable"
update_config_literal "retronas_msx_net_ftp_port"
update_config_literal "retronas_msx_net_ftp_pasv_min"
update_config_literal "retronas_msx_net_ftp_pasv_max"
update_config_literal "retronas_msx_net_smb_enable"
update_config_literal "retronas_msx_net_share"
update_config_literal "retronas_msx_net_msxpi_enable"
update_config_literal "retronas_msx_net_msxpi_bridge"
update_config_literal "retronas_msx_net_msxpi_port"
update_config_literal "retronas_msx_net_msxpi_serial"

# DriveWire for Tandy CoCo and Dragon
update_config_literal "retronas_drivewire_path"
update_config_literal "retronas_drivewire_tcp_enable"
update_config_literal "retronas_drivewire_tcp_host"
update_config_literal "retronas_drivewire_tcp_port"
update_config_literal "retronas_drivewire_serial_enable"
update_config_literal "retronas_drivewire_serial_port"
update_config_literal "retronas_drivewire_serial_baud"
update_config_literal "retronas_drivewire_ui_enable"
update_config_literal "retronas_drivewire_ui_host"
update_config_literal "retronas_drivewire_ui_port"
update_config_literal "retronas_drivewire_backend"
update_config_literal "retronas_drivewire_build_rs"

# PiEconetBridge / AUN file server
update_config_literal "retronas_econet_aun_port"
update_config_literal "retronas_econet_aun_network"
update_config_literal "retronas_econet_aun_station"
update_config_literal "retronas_econet_aun_path"
update_config_literal "retronas_econet_aun_hardware"
update_config_literal "retronas_econet_aun_wire_device"
update_config_literal "retronas_econet_aun_wire_net"
update_config_literal "retronas_econet_aun_dynamic_net"
update_config_literal "retronas_econet_aun_dynamic_ack"

# Unix Workstation NetBoot (SGI IRIX, Sun SPARC, DEC VAX)
update_config_literal "retronas_workstation_netboot_path"
update_config_literal "retronas_workstation_netboot_server_ip"
update_config_literal "retronas_workstation_sun_arch"

# Arcade NetBoot (Sega NAOMI / Chihiro / Triforce)
update_config_literal "retronas_arcade_netboot_root"
update_config_literal "retronas_arcade_netboot_host"
update_config_literal "retronas_arcade_netboot_port"
update_config_literal "retronas_arcade_netboot_netdimm_port"
update_config_literal "retronas_arcade_netboot_keepalive"
update_config_literal "retronas_arcade_netboot_connect_timeout"

# NeXT Legacy bootpd / NFSv2 NetBoot and PDP-11 TU58FS
update_config_literal "retronas_next_netboot_path"
update_config_literal "retronas_pdp11_tu58_path"
update_config_literal "retronas_next_server_ip"
update_config_literal "retronas_next_subnet"
update_config_literal "retronas_next_gateway"
update_config_literal "retronas_next_bootfile"
update_config_literal "retronas_tu58_port"
update_config_literal "retronas_tu58_bind"
update_config_literal "retronas_tu58_serial"
update_config_literal "retronas_tu58_baud"

# Amiga Fizz / Fitz and amiga-smbfs
update_config_literal "retronas_amiga_net_path"
update_config_literal "retronas_amiga_net_roms"
update_config_literal "retronas_amiga_net_share"
update_config_literal "retronas_amiga_net_guest"
update_config_literal "retronas_amiga_net_smb_server"
update_config_literal "retronas_amiga_net_workgroup"
update_config_literal "retronas_amiga_net_fizz_enable"
update_config_literal "retronas_amiga_net_fizz_port"
update_config_literal "retronas_amiga_net_fizz_readonly"

# ROM Manager and NAS-agnostic RomM bridge
update_config_literal "retronas_romm_library_path"
update_config_literal "retronas_rom_manager_roms_path"
update_config_literal "retronas_rom_manager_bios_path"
update_config_literal "retronas_rom_manager_saves_path"
update_config_literal "retronas_rom_manager_savestates_path"
update_config_literal "retronas_rom_manager_link_strategy"
update_config_literal "retronas_rom_manager_web_enable"
update_config_literal "retronas_rom_manager_web_host"
update_config_literal "retronas_rom_manager_web_port"
update_config_literal "retronas_rom_manager_system_dat"
update_config_literal "retronas_rom_manager_romm_url"
update_config_literal "retronas_rom_manager_romm_token"
update_config_literal "retronas_rom_manager_romm_user"
update_config_literal "retronas_rom_manager_romm_password"

# Optional standalone RomM Docker stack
update_config_literal "retronas_romm_standalone_image"
update_config_literal "retronas_romm_standalone_min_version"
update_config_literal "retronas_romm_standalone_db_image"
update_config_literal "retronas_romm_standalone_valkey_image"
update_config_literal "retronas_romm_standalone_external_valkey"
update_config_literal "retronas_romm_standalone_port"
update_config_literal "retronas_romm_standalone_dir"
update_config_literal "retronas_romm_standalone_env"
update_config_literal "retronas_romm_standalone_assets_path"
update_config_literal "retronas_romm_standalone_config_path"
update_config_literal "retronas_romm_standalone_enable"

# Cross-console save vault
update_config_literal "retronas_save_vault_path"
update_config_literal "retronas_save_vault_backend"
update_config_literal "retronas_save_vault_ai_identify"
update_config_literal "retronas_save_vault_timer"
update_config_literal "retronas_save_vault_watch"

# The installer is pinned to 0.9.0. Existing 0.2.0 through 0.8.1 default pins must move with it.
if grep -q '^retronas_resfork_version: "0.2.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.2.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.3.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.3.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.4.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.4.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.5.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.5.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.6.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.6.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.7.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.7.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.8.0"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.8.0"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi
if grep -q '^retronas_resfork_version: "0.8.1"' ${ANCFG}
then
  sed -i 's/^retronas_resfork_version: "0.8.1"/retronas_resfork_version: "0.9.0"/' ${ANCFG}
fi

# FidoNet / fsxNet node (binkd + Husky hpt). Passwords are never stored here.
update_config_literal "retronas_fidonet_path"
update_config_literal "retronas_fidonet_address"
update_config_literal "retronas_fidonet_domain"
update_config_literal "retronas_fidonet_sysname"
update_config_literal "retronas_fidonet_sysop"
update_config_literal "retronas_fidonet_location"
update_config_literal "retronas_fidonet_uplink"
update_config_literal "retronas_fidonet_uplink_host"
update_config_literal "retronas_fidonet_uplink_port"
update_config_literal "retronas_fidonet_port"
update_config_literal "retronas_fidonet_poll_minutes"
update_config_literal "retronas_fidonet_retro_zone"
update_config_literal "retronas_fidonet_dialup_enable"
update_config_literal "retronas_fidonet_modem_enable"
update_config_literal "retronas_fidonet_serial_device"
update_config_literal "retronas_fidonet_serial_baud"
update_config_literal "retronas_fidonet_bbs_link"

# LanDisc is pinned to v0.6.0. Move existing installs that copied the old default pins.
if grep -q '^retronas_landisc_version: "v0.2.0"' ${ANCFG}
then
  sed -i 's|^retronas_landisc_version: "v0.2.0"|retronas_landisc_version: "v0.6.0"|' ${ANCFG}
fi
if grep -q '^retronas_landisc_image_tag: "0.2.0"' ${ANCFG}
then
  sed -i 's|^retronas_landisc_image_tag: "0.2.0"|retronas_landisc_image_tag: "0.6.0"|' ${ANCFG}
fi
if grep -q '^retronas_landisc_image: "ghcr.io/crazyp-industries/landisc:0.2.0"' ${ANCFG}
then
  sed -i 's|^retronas_landisc_image: "ghcr.io/crazyp-industries/landisc:0.2.0"|retronas_landisc_image: "ghcr.io/crazyp-industries/landisc:0.6.0"|' ${ANCFG}
fi
if grep -q '^retronas_landisc_afp_image: "ghcr.io/crazyp-industries/landisc-afp:0.2.0"' ${ANCFG}
then
  sed -i 's|^retronas_landisc_afp_image: "ghcr.io/crazyp-industries/landisc-afp:0.2.0"|retronas_landisc_afp_image: "ghcr.io/crazyp-industries/landisc-afp:0.6.0"|' ${ANCFG}
fi
