# Peer Analysis Tool 👥

![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue)
![Language: Bash](https://img.shields.io/badge/language-Bash-green)

A Bash script that shows who your Bitcoin node is connected to: how many peers, on which networks, in which countries and with which internet companies. It prints the report on screen and can send it to Telegram.

**Current version: `peer_reportv3.sh` (31 Dec 2026).** Written for Bitcoin Core in Umbrel's Bitcoin Node app, and run on a Raspberry Pi 5 with Bitcoin Core 32.1.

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
🗺 COUNTRY (12)
🇺🇸 United States   15
🇩🇪 Germany          9
🇫🇷 France           5
🇬🇧 United Kingdom   4
🇯🇵 Japan            3
   Other countries 12
──────────────
🏢 INTERNET COMPANY (33)
Example Hosting     5
Example Broadband   4
Example Cloud       3
Example Telecom     2
Example Fibre       2
Other companies    31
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
📦 FIRST WITH BLOCKS
Last 24h: 140 blocks
🇩🇪 Example Hostin  40ms  50
🇺🇸 Example Broadb  90ms  12
🧅 Tor            310ms   8
   No longer here        70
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
| Other countries, Other companies | The number of **peers** outside the top five. The number in the heading brackets counts the countries or companies |
| Not found | The address is not in the lookup table |
| Top country, Top company | Share of your public IPv4 peers |
| Different companies: 7 of 7 ✅ | Your 7 clearnet outbound peers are with 7 different companies, so no single company's fault can cut them all off. ⚠️ means at least two share a company, which is worth watching but is not an emergency |
| Typical ping | The middle value for clearnet peers |
| Encrypted | Peers using the encrypted v2 connection (BIP 324) |
| First with blocks | The peers that told your node about new blocks first, with their ping and number of blocks |
| No longer here | Blocks first announced by peers that have since disconnected |
| Since | Changes since the latest report that is at least 20 hours old, or since your oldest report if none is |

On screen only, there is also a list of the software the peers say they run. Peers can report anything, so treat it as a guide.

## What you need

- Bitcoin Core in Docker. The script expects Umbrel's container name, `bitcoin_app_1`, RPC port 8332 and data folder `/data/bitcoin`. The name and port are near the top of the script. The folder is in the two `bitcoin-cli` commands.
- `docker` (usable without sudo), `jq`, `curl`, `awk` and `tar`
- About 33 MB for the lookup tables, which are downloaded on the first run
- A Telegram bot token and chat ID, if you want the message

## Setup

**1. Download the script**

```bash
cd ~ && curl -fsSLO https://raw.githubusercontent.com/chiefbsol-cloud/peer-analysis-tool/main/peer_reportv3.sh && chmod 700 peer_reportv3.sh
```

**2. Try it on screen only**

```bash
./peer_reportv3.sh screen
```

**3. Add your Telegram details (optional)**

If you already use `block_delayv10.sh` from [block-analysis-tool](https://github.com/chiefbsol-cloud/block-analysis-tool) in your home folder, there is nothing to do. The script reads the details from there.

Otherwise, create a file called `peer_report_telegram.conf` in your home folder with these two lines and your own values:

```
TELEGRAM_CHAT_ID="YOUR_CHAT_ID"
TELEGRAM_BOT_TOKEN="YOUR_BOT_TOKEN"
```

Then make the file private and point the script to it:

```bash
chmod 600 ~/peer_report_telegram.conf
sed -i 's|^CREDS_FILE="$HOME/block_delayv10.sh"|CREDS_FILE="$HOME/peer_report_telegram.conf"|' ~/peer_reportv3.sh
```

Never commit your real values.

**4. Send a report**

```bash
./peer_reportv3.sh
```

**5. Run it every day (optional)**

Run `crontab -e` and add this line, using your own home folder. This one runs at 07:10:

```
10 7 * * * mkdir -p "$HOME/logs/peer_report" && /bin/bash "$HOME/peer_reportv3.sh" >> "$HOME/logs/peer_report/cron.log" 2>&1
```

## Privacy

- Peer addresses are looked up on your own machine. They are never shown or sent anywhere. They are held in temporary files that are deleted when the script ends.
- The Telegram message holds totals, countries and company names only.
- `~/logs/peer_report/history.txt` keeps the time and three totals for each report.

## Limits

- **The company names can be wrong.** The makers of the lookup tables warn that the data on npm, which this version downloads, contains errors, and that they have stopped updating it there. The tables used here are from June 2026. Treat company names as a guide.
- Countries come from an address lookup. They show where an address is registered or hosted, which may not be where the person is.
- Only IPv4 peers get a country and company. IPv6 peers are counted under Clearnet but not looked up. Tor and I2P peers have no visible location.
- "First with blocks" is the first peer that your node's log names. It covers the last 24 hours, or the time since the node started if that is shorter.

## Check your copy

Run this before changing anything in the file. Expected: `c248c2806b161432` (140 lines).

```bash
sha256sum peer_reportv3.sh | cut -c1-16
```

## Versions

| Version | Date | Change |
|------|------|---------|
| v3 | 31 Dec 2026 | Clearer wording. First version published here |
| v2 | 31 Dec 2026 | Added connections, first with blocks and changes since the last report |
| v1 | 31 Dec 2026 | Peers, networks, countries, companies and diversity |

## Credits and licence

The script is under the [MIT licence](LICENSE). The lookup tables are not included here. The script downloads them from [ip-location-db](https://github.com/sapics/ip-location-db), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/):

- Countries: [IP Geolocation by DB-IP](https://db-ip.com/)
- Companies: [RouteViews](https://www.routeviews.org/), [DB-IP](https://db-ip.com/) and the [NRO](https://www.nro.net/)
