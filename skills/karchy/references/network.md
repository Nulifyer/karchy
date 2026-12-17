# Network, trusted networks, DNS and sharing

Read this before you change a network setting, the trusted-network list, DNS, the firewall, or local sharing. Each command's header comment in `/usr/share/karchy/bin` holds the detail.

## Who owns what

Each job has one owner. Change a setting through its owner, not around it.

| Job | Owner | How to change it |
| --- | --- | --- |
| Connections and saved networks | NetworkManager | `karchy-network-profile`, `nmcli` |
| Name resolution | systemd-resolved | Do not edit `/etc/resolv.conf` |
| Upstream DNS servers | karchy | `karchy-network-dns set` |
| Which networks are trusted | karchy | `karchy-trusted-networks set` |
| `.local` names and announcements | avahi, switched by karchy | Follows trust. No setting |
| Incoming firewall rules | ufw | `sudo ufw ...` for the user's own rules |
| VPN tunnel, its DNS and kill switch | karchy's VPN (`karchy-vpn`, part of karchy-settings), once set up | Leave it alone: the user changes it in the network panel or Settings › Network › VPN |

## Reading the state

All of these need no password. Prefer them to parsing files.

- `karchy-network-status --json` describes the real link (Wi-Fi or Ethernet), never a VPN tunnel. A VPN is a separate block.
- `karchy-trusted-networks status --json` lists active connections with `trusted` and a `reason`.
- `karchy-network-dns status` shows the DNS settings and each device's state.
- `karchy-localsend-firewall status` shows whether ufw is on and where karchy opened sharing ports.
- `karchy-network-privacy status` prints `announcing` or `quiet`.
- `karchy-network-profile list --json` lists saved Wi-Fi and Ethernet networks.
- `karchy-network-country status` shows the Wi-Fi country.

`karchy settings network` opens Settings at the Network page.

## Trusted networks

Trust decides three things at once: sharing ports, DNS, and the VPN's Auto mode.

- Mark a network with `karchy-trusted-networks set <connection-uuid> <true|false>`. It asks for a password through polkit. The network must be connected, because trust records the router's MAC address and, for Wi-Fi, the name and security.
- Never edit `/etc/karchy/trusted-networks`. The command is its only writer.
- Trust is a security decision. Trust a network only when the user names it. Do not trust a network to make something work.
- If `reason` is `different router`, `router unknown` or `needs re-trust`, the network is not trusted even though a record exists. Report the reason. Trust it again only if the user confirms that the network is theirs.

## DNS

On a network that is not trusted, karchy applies its own DNS to the live connection. The default is Quad9 over TLS. A trusted network keeps the router's DNS, so names like `nas.lan` work.

With karchy's VPN connected, every name goes to the VPN's DNS server, whatever the DNS settings say (in On mode, a trusted router still answers its own names). Where the VPN is needed, the link carries karchy's encrypted servers only for the time before the tunnel is up, and karchy takes the VPN's answer about trust. A name that fails while the VPN protects is the VPN's DNS server's to answer: check `karchy-vpn status`, not the DNS settings.

- Change settings with `karchy-network-dns set key=value...`. It asks for a password through polkit and writes `/etc/karchy/dns`. Do not write that file by hand.
- Keys: `provider=quad9|cloudflare|custom|network`, `servers=` (custom only), `encrypted=yes|no`, `trusted=yes|no`, `fallback=yes|no`.
- `fallback=no` means "encrypted only". On a network that blocks DNS over TLS, or behind a sign-in page, name lookups then fail. Warn the user before you set it.
- Do not set DNS on a saved profile with `nmcli connection modify`, with `resolvectl`, or globally. karchy changes only the applied connection. A global setting overrides a VPN's DNS.
- Device states in `status`: `applied`, `network`, `waiting`, `portal`, `fallback`, `blocked`, `vpn`. `fallback` means the encrypted servers did not answer and the network's DNS is in use until the next connect; karchy posts one notification ("Encrypted DNS is off on <network>") when a link falls back, and `status` lists that link with `"dns": "network"` and `"reason": "encrypted-dns-unreachable"` (`blocked` has the same reason). `vpn` means the VPN's DNS answers every name on that link.
- Log: `journalctl -t karchy-network-dns`.

## Sharing and the firewall

- ufw is on and denies incoming connections.
- karchy opens LocalSend's port (53317), and while each is installed KDE Connect's ports (1714 to 1764), Jellyfin's (8096) and Plex's (32400), only on the devices of trusted connections. `karchy-localsend-firewall` does this as root from NetworkManager's dispatcher. Do not run it by hand and do not remove its ufw rules.
- avahi runs only while a trusted network is connected and is masked otherwise. If `.local` names or printers do not resolve, check trust first. Do not unmask or enable avahi by hand.
- To open a port for the user's own service, plan it with the user and add the user's own rule with `sudo ufw allow ...`. Prefer a rule limited to an interface or source network. Say how to remove it (`sudo ufw delete allow ...`).

## Saved networks and Wi-Fi

- `karchy-network-profile set <uuid> <setting> <value...>` changes a saved network without a password (for a standard user: a network of their own; one saved for everyone asks for an administrator): `autoconnect`, `metered`, `band`, `private-address`, `ip auto`, `ip manual <address/prefix> <gateway> [dns...]`. Exit 2 means the value was refused and nothing changed.
- A change to IP settings or the private address reconnects a network in use. Tell the user first when they work over that connection.
- `karchy-network-profile forget <uuid>` deletes a saved network and its password.
- `karchy-network-profile join <ssid> open|owe|wpa|sae|eap [identity [domain]]` joins a network that isn't saved yet, and `join-hidden <ssid> open|wpa` one that doesn't announce its name. Both read the password from stdin and print the new profile's UUID. Never put a Wi-Fi password on a command line. Exit 3 means the network refused the password; exit 2 another refusal, with one sentence on stderr.
- Who a joined network is saved for depends on who joins it (`karchy-network-profile owner` prints `everyone` or `me`). An administrator's join is saved for everyone on the computer and connects before anyone signs in. A standard user's join needs no administrator: the network is saved for that person alone, other people don't see it, its password is in their login keyring (see `karchy-keyring`), and it connects once they sign in. `karchy-network-agent.service` (a user service) hands NetworkManager those passwords; if such a network asks for its password at every sign-in, check `systemctl --user status karchy-network-agent` and `karchy-keyring status` (a locked keyring holds the password only until sign-out). Do not move a password into or out of the keyring by hand.
- `karchy network band [auto|2.4|5|6]` pins the Wi-Fi band for the active connection. A connection that iwd runs (NetworkManager with `wifi.backend=iwd`) takes only `auto`: iwd chooses the band itself, and the command refuses a pin with exit 1. A saved network that is not in use (`karchy-network-profile set <uuid> band`) is refused the same way while NetworkManager is set to `wifi.backend=iwd`.
- `karchy-network-country set <XX|auto>` sets the Wi-Fi country. It asks for a password through polkit. Without a country, 6 GHz stays off. `auto` follows the time zone; with "Set time zone automatically" on, the last place it found without a VPN.
- `karchy-restart-wifi` unblocks and restarts Wi-Fi.
- `karchy airplane on|off|toggle|status` controls every radio. No password. `off` turns back on only the radios that were on when airplane mode was turned on (Bluetooth that was off stays off). The same switch is at the top of Settings › Network and in the network panel's top row.
- `karchy-network-password <interface>` prints the active Wi-Fi password. Do not run it unless the user asks for the password, and do not repeat the output elsewhere.

## Sign-in pages

karchy detects a captive portal and opens a sign-in window (`karchy-network-captive-portal <url>`), in a browser profile of its own that is deleted when the sign-in ends: nothing of the sign-in reaches the person's browser. While a portal waits, the connection uses the network's DNS. This is expected. Do not change DNS settings to "fix" it.

## VPN

karchy's VPN is part of karchy: a WireGuard profile set up in Settings › Network › VPN, with Off, Auto and On modes and a kill switch. `karchy-vpn status` says what it does; `karchy-network-vpn status` lists the VPN profiles and which one it uses. Leave it alone (see SKILL.md): its mode, profiles (`karchy-network-vpn import`, `setup`, `remove`) and kill switch are the user's to change, in the network panel or Settings. `karchy-network-vpn switch <uuid> on|off` connects other kinds of VPN profile (OpenVPN and the like), which karchy's VPN doesn't run. The firewall is a system-level change: plan it with the user.
