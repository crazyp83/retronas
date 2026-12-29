# Cockpit administration

RetroNAS can be administered from Cockpit on port 9090 after the Cockpit
module is installed. The RetroNAS plugin is installed by default with
Cockpit.

## Open the UI

1. Install **cockpit** from the RetroNAS Install menu, or run
   `ansible-playbook /opt/retronas/ansible/install_cockpit.yml`.
2. Browse to `https://retronas.local:9090` (or the host IP).
3. Sign in with a Linux account that can use `sudo`. Unlock administrative
   access in Cockpit if the plugin reports limited privileges.
4. Open **RetroNAS** in the Cockpit tools list.

The terminal menu (`sudo retronas`) is unchanged.

## Pages

* **Dashboard** — git branch and commit, update availability, disk usage of
  `retronas_path`, and service status.
* **Modules** — every Install menu module, searchable and filterable by
  category. Install and reinstall run the same Ansible playbooks as the
  terminal menu. Live playbook output is streamed into the page. Remove
  stops and disables the module services; RetroNAS has no uninstall
  playbooks, so packages and data stay on disk.
* **Services** — start, stop, restart, enable, disable, and journal for
  units named in RetroNAS menus.
* **Configuration** — `retronas_vars.yml` keys, network and firewalld zone
  helpers, and `/etc/retronas/ai-lookup.env` with secrets masked.
* **Tools** — menu helper scripts with form fields instead of dialog
  prompts.
* **Updates** — pull the current fork branch, show the changelog, switch
  branch.
* **Logs** — Ansible log and Cockpit journal.
* **Menus** — the same menu tree as the dialog UI, generated from
  `config/menu/*.json`. New modules appear automatically.
* **Mobile** — RetroNAS API status, QR pairing, and hashed device tokens
  for the native apps. Install the `retronas-api` module first.

## Firewall

Cockpit uses TCP 9090. The existing firewalld rules open `cockpit` in the
retro and modern zones. When `retronas-mgmt` is enabled, ssh and Cockpit
are also allowed there. With `retronas_net_mgmt_exclusive: true`, ssh and
Cockpit are closed outside the management interfaces. The zone helper
keeps its lockout guard.

## Refresh the plugin

```bash
sudo ansible-playbook /opt/retronas/ansible/install_cockpit-retronas.yml
```
