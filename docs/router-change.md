# Runbook: the home router changed and forge/nuc/berryin dropped off the tailnet

Written after the December 2026 router swap (old LAN `192.168.10.x`, gateway
`192.168.10.254` → FRITZ!Box, `192.168.178.x`, gateway `192.168.178.1`).

## Symptom

`tailscale status` on the laptop shows the home boxes `offline, last seen <time
of the swap>`, while the laptop itself (on the new Wi-Fi) is fine:

```
100.108.223.114  berryin  ...  offline, last seen 3h ago
100.111.180.28   forge    ...  offline, last seen 3h ago
100.68.60.57     nuc      ...  offline, last seen 3h ago
```

Tailscale itself is not the problem — it does not care which router or subnet
it is behind. A box goes offline on the tailnet only when it has no route to
the internet.

## Cause

Each box had a **static IP set by hand with `nmcli`** (`ipv4.method: manual`,
`192.168.10.x/24`, gateway `192.168.10.254`). None of it came from the NixOS
config, which always meant DHCP. On the new router the old gateway does not
exist, so the boxes were cabled and powered, visible to the FRITZ!Box as
`PC-192-168-10-<n>`, but cut off — and invisible to a scan of the new subnet.

The same applies to anything else that was given a static address: printer
(`192.168.10.46`), access points, appliances.

Since this incident nuc and forge declare a DHCP profile (`lan-dhcp` in
`modules/server.nix`), so a hand-set static IP cannot persist on them.
berryin is Raspberry Pi OS and is not covered: keep it on DHCP.

## 1. Find out what the laptop is on

```bash
nmcli -t -f NAME,TYPE,DEVICE connection show --active   # Wi-Fi or wired, which SSID
ip -4 addr show | grep inet                              # the laptop's address → the new subnet
ip route | grep default                                  # the router (also its admin page)
```

## 2. Look for the boxes on the new subnet

```bash
nix shell nixpkgs#nmap -c nmap -sn 192.168.178.0/24                 # who is up
nix shell nixpkgs#nmap -c nmap -Pn -p22 --open 192.168.178.2-254    # who runs sshd (catches hosts that ignore ping)
```

FRITZ!Box names DHCP clients after their hostname (`forge.fritz.box`). If a
box is there, it is fine; it will be back on the tailnet within a minute.

## 3. If they are not there: check the router's device list

`http://192.168.178.1` → Home Network → Network (*Heimnetz → Netzwerk*).

- Listed as `PC-<old-ip>` → cabled fine, **static IP on the box**. Go to 4.
- Not listed at all → physical: power, cable in a yellow LAN port (not WAN/DSL),
  link LED, any switch from the old setup still powered and uplinked.

## 4. Reach the boxes on their old addresses from the laptop

The laptop is on the same layer-2 network (the FRITZ!Box bridges Wi-Fi and
LAN), so giving it a temporary address in the old range is enough. Run in a
real terminal — the Claude Code `!` sandbox has no `sudo`:

```bash
sudo ip addr add 192.168.10.250/24 dev wlp0s20f3
nix shell nixpkgs#nmap -c nmap -Pn -p22 --open 192.168.10.0/24
nix shell nixpkgs#nmap -c nmap -Pn -sV -p22 <ips that answered>
```

Use `-Pn`: some hosts drop ping and a plain scan misses them (it missed nuc and
forge the first time). Telling them apart by the sshd banner:

| Banner                              | What it is                           |
|-------------------------------------|--------------------------------------|
| `OpenSSH 10.x` (no distro tag)      | NixOS — forge or nuc                 |
| `OpenSSH 9.2p1 Debian ...`          | Raspberry Pi OS — berryin            |
| `Dropbear`                          | some appliance, not ours — leave it  |

On the day: berryin `.145`, forge `.105`, nuc `.113`.

Connecting by IP through the host alias (`-o HostName=<ip> forge`) keeps the
right user and key. If you guessed the wrong alias, the host-key prompt says
which machine it really is (`This host key is known by ... forge`) — that is
the identification, and it is safe to accept.

## 5. Switch each box to DHCP

Does not need `sudo`: `andreas` is in the `networkmanager` group, which is
allowed to change connections. `setsid nohup` lets the reconnect finish after
the SSH session dies with the old address.

```bash
ssh -o HostName=<old-ip> <host> 'c=$(nmcli -g NAME,TYPE con show --active | grep 802-3-ethernet | head -1 | cut -d: -f1); echo "conn: $c"; nmcli con mod "$c" ipv4.method auto ipv4.addresses "" ipv4.gateway "" ipv4.dns "" && setsid nohup nmcli con up "$c" >/dev/null 2>&1 < /dev/null & sleep 1'
```

It prints `conn: Wired connection N` and then **hangs — that is success**: the
address under the session just went away. Ctrl-C, then re-run the step-2 scan.

To inspect a profile first (`-f ipv4.method` is rejected together with
`--active`, so name the connection):

```bash
nmcli -f ipv4.method,ipv4.addresses,ipv4.gateway con show "Wired connection 1"
```

On berryin's Raspberry Pi OS the same `nmcli` commands work (it uses
NetworkManager); there `sudo` also works with the Pi's own password. On forge
the sudo password is not the laptop's, which is why the sudo-free form exists.

## 6. Clean up

```bash
sudo ip addr del 192.168.10.250/24 dev wlp0s20f3
tailscale status | grep -E 'berryin|nuc|forge'      # all online
```

Then on the FRITZ!Box, for berryin, forge and nuc: *"Always assign this
network device the same IPv4 address"*. Stable addresses come from the router
from now on, never from the box.

On the day they came back as berryin `192.168.178.30`, forge `.31`, nuc `.32`.

## Afterwards

- **Wake-on-LAN** keeps working: it is addressed by MAC (`38:05:25:37:b8:40`),
  not IP. `ssh jumpbox wakeonlan 38:05:25:37:b8:40`. If you use the `-i`
  broadcast form, the broadcast is now `192.168.178.255`. After forge's next
  reboot, `sudo ethtool eno2 | grep Wake-on` should still read `g`.
- **Printer** is still static on `192.168.10.46`: switch it to DHCP in its own
  settings, reserve it on the FRITZ!Box, and update `deviceUri` in
  `hosts/nixos/default.nix` (or use its `.fritz.box` name).
- **SSH by LAN IP**: a reused address may trip a changed-host-key warning;
  `ssh-keygen -R <ip>`. The tailnet names (`*.taile6c0b.ts.net`) never change.
