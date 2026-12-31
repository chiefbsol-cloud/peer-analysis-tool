# Peer Analysis Tool 👥

![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue)
![Language: Bash](https://img.shields.io/badge/language-Bash-green)

A Bash script that shows who your Bitcoin node is connected to: how many peers, on which networks, in which countries and with which internet companies. It prints the report on screen and can send it to Telegram.

**Current version: `peer_reportv4.sh` (31 Dec 2026).** Written for Bitcoin Core in Umbrel's Bitcoin Node app, and run on a Raspberry Pi 5 with Bitcoin Core 32.1.

Crafted by [@chiefb_sol on X](https://x.com/chiefb_sol), vibe coding with Claude.

**Disclaimer:** use this script at your own risk. Read it and test it before you rely on it.

## Example

The figures below are made up.

```
👥 Peer Report
🌍 Peers:          60
   Inbound:        50
   Outbound:       10
──────────────
🔌 NETWORK
Clearnet           48
Tor                10
I2P                 2
──────────────
🗺 COUNTRY
12 countries in total

                Peers
🇺🇸 United States   15
🇩🇪 Germany          9
🇫🇷 France           5
🇬🇧 United Kingdom   4
🇯🇵 Japan            3
   All the rest    12
──────────────
🏢 INTERNET COMPANY
33 companies in total

                Peers
Example Hosting     5
Example Broadband   4
Example Cloud       3
Example Telecom     2
Example Fibre       2
All the rest       31
Not found           1
──────────────
🧭 DIVERSITY
Top country:  31%
  United States
Top company:  10%
  Example Hosting
Outbound:     10
  Clearnet:   7
  Tor/I2P:    3
Different companies: 7 of 7 ✅
──────────────
🔗 CONNECTIONS
Typical ping:  70ms
Encrypted:     25 of 60
Longest here:  4d 2h
──────────────
📦 FIRST TO TELL US
   ABOUT NEW BLOCKS
140 blocks in 24h

               Blocks
🇩🇪 Example Hostin  80
🇺🇸 Example Broadb  32 left
🧅 Tor             18
   Left, unknown   10
──────────────
📈 SINCE 30 Dec 07:10
Peers:     60  (+2)
Countries: 12  (same)
Companies: 33  (-1)

🕒 Time: 07:10 UTC, Thu Dec 31 2026
```

## How to read it

| On the report | Meaning |
|------|---------|
| Inbound | Nodes that connected to yours |
| Outbound | Nodes that yours chose to connect to |
| Clearnet | The ordinary internet, as opposed to Tor or I2P |
| Internet company | The company that supplies the peer's internet connection or server. It is usually not a Bitcoin company |
| All the rest | Everything outside the top five, added together. In the country and company lists this is a number of **peers** |
| Not found | The address is not in the lookup table |
| Top country, Top company | Share of your public IPv4 peers |
| Different companies: 7 of 7 ✅ | Your 7 clearnet outbound peers are with 7 different companies, so no single company's fault can cut them all off. ⚠️ means at least two share a company, which is worth watching but is not an emergency |
| Typical ping | The middle value for clearnet peers |
| Encrypted | Peers using the encrypted v2 connection (BIP 324) |
| First to tell us about new blocks | How many new blocks each peer told your node about before any other peer did. Passing a block on does not mean the peer mined it |
| left | The peer has since disconnected |
| Left, unknown | Blocks from peers that disconnected before the script could note who they were |
| Since | Changes since the latest report that is at least 20 hours old, or since your oldest report if none is |

On screen only, there is also a list of the software the peers say they run. Peers can report anything, so treat it as a guide.

## What you need

- Bitcoin Core in Docker. The script expects Umbrel's container name, `bitcoin_app_1`, RPC port 8332 and data folder `/data/bitcoin`. The name and port are near the top of the script. The folder is in the two `bitcoin-cli` commands.
- `docker` (usable without sudo), `jq`, `curl`, `awk` and `tar`
- Space for two lookup tables, which are downloaded on the first run and refreshed about once a month
- A Telegram bot token and chat ID, if you want the message

## Setup

**1. Download the script**

```bash
cd ~ && curl -fsSLO https://raw.githubusercontent.com/chiefbsol-cloud/peer-analysis-tool/main/peer_reportv4.sh && chmod 700 peer_reportv4.sh
```

**2. Try it on screen only**

```bash
./peer_reportv4.sh screen
```

**3. Add your Telegram details (optional)**

Create a file called `peer_report_telegram.conf` in your home folder with these two lines and your own values:

```
TELEGRAM_CHAT_ID="YOUR_CHAT_ID"
TELEGRAM_BOT_TOKEN="YOUR_BOT_TOKEN"
```

Then make it private:

```bash
chmod 600 ~/peer_report_telegram.conf
```

If you already use `block_delayv10.sh` from [block-analysis-tool](https://github.com/chiefbsol-cloud/block-analysis-tool) in your home folder, you can skip this. The script reads the details from there when the file above does not exist.

Never commit your real values.

**4. Send a report**

```bash
./peer_reportv4.sh
```

**5. Schedule it (optional)**

Run `crontab -e` and add these two lines:

```
5,35 * * * * /bin/bash "$HOME/peer_reportv4.sh" remember >> "$HOME/logs/peer_report/cron.log" 2>&1
10 7 * * * /bin/bash "$HOME/peer_reportv4.sh" >> "$HOME/logs/peer_report/cron.log" 2>&1
```

The first line notes new peers every 30 minutes and sends nothing. Without it, blocks from peers that have left can only be named if a report ran while they were connected. The second line sends the report at 07:10. Run step 2 or 4 once before you schedule it, so that the tables and folder exist.

## Options

| Command | What it does |
|------|---------|
| `./peer_reportv4.sh` | Report on screen and to Telegram |
| `./peer_reportv4.sh screen` | Report on screen only |
| `./peer_reportv4.sh remember` | No report. Notes the country and company of new peers |
| `./peer_reportv4.sh compare` | No report. Shows how company names differ from the table used by v1 to v3, if you still have it |

## Privacy

- Peer addresses are looked up on your own machine. They are never shown or sent anywhere. They are held in temporary files that are deleted when the script ends.
- The Telegram message holds totals, countries and company names only.
- `~/logs/peer_report/peers.txt` keeps the number, country and company of each peer for up to two days after it was last seen, and never its address.
- `~/logs/peer_report/history.txt` keeps the time and three totals for each report.

## Limits

- **Company names are a guide.** They come from a lookup table and can be wrong. v1 to v3 used an older table that its makers say contains errors. v4 uses their corrected one. On the author's node the two agreed on 51 of 54 peers.
- Each new table is checked before it is used. If it cannot be downloaded or looks wrong, the script keeps the table it already has.
- Countries come from an address lookup. They show where an address is registered or hosted, which may not be where the person is.
- Only IPv4 peers get a country and company. IPv6 peers are counted under Clearnet but not looked up. Tor and I2P peers have no visible location.
- "First to tell us" is the first peer that your node's log names. It covers the last 24 hours, or the time since the node started if that is shorter.

## After an umbrelOS update

An umbrelOS update can remove your cron jobs, the tools you installed and your Docker access. A power cut has done the same. The script and its files in your home folder stay. Install the tools again, run `sudo usermod -aG docker umbrel`, log out and back in, then repeat step 5.

## Check your copy

Run this before changing anything in the file. Expected: `fc882273abbca22a` (203 lines).

```bash
sha256sum peer_reportv4.sh | cut -c1-16
```

## Versions

| Version | Date | Change |
|------|------|---------|
| v4 | 31 Dec 2026 | Corrected company table, refreshed monthly. Remembers peers that have left. Lists say what they count. Ping removed from the block list. Separate file for Telegram details |
| v3 | 31 Dec 2026 | Clearer wording. First version published here |
| v2 | 31 Dec 2026 | Added connections, first with blocks and changes since the last report |
| v1 | 31 Dec 2026 | Peers, networks, countries, companies and diversity |

## Related tools

- [block-analysis-tool](https://github.com/chiefbsol-cloud/block-analysis-tool): how quickly new blocks reach your node
- [bitaxe-power-analysis](https://github.com/chiefbsol-cloud/bitaxe-power-analysis): report cards for your miners

## Credits and licence

The script is under the [MIT licence](LICENSE). The lookup tables are not included here. The script downloads them from [ip-location-db](https://github.com/sapics/ip-location-db):

- Countries: [IP Geolocation by DB-IP](https://db-ip.com/), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Companies: ip-location-db `origin-asn`, under the [Public Domain Dedication and License](https://opendatacommons.org/licenses/pddl/1-0/), built from public data by the regional internet registries, [RouteViews](https://www.routeviews.org/) and [RIPE RIS](https://ris.ripe.net/)
