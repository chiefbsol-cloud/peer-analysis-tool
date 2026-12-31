#!/bin/bash
# Peer report: how many peers your Bitcoin node has, on which networks, in which countries and with which providers
# v2 (31 Dec 2026): changes since the last report, connection quality, who announced new blocks first (last 24 hours),
#                   and, on screen only, the software the peers run
# v3 (31 Dec 2026): clearer wording: inbound and outbound, the top country and internet company named
# Crafted by @chiefb_sol vibecoding with Claude
# Peer addresses are looked up on this machine and are never shown or sent anywhere. Country data by DB-IP.com (CC BY 4.0)
# Use: ./peer_reportv3.sh            screen and Telegram
#      ./peer_reportv3.sh screen     screen only
set -uo pipefail
export LC_ALL=C
BITCOIN_CONTAINER="bitcoin_app_1"
BITCOIN_RPC_PORT=8332
CREDS_FILE="$HOME/block_delayv10.sh"      # the Telegram details are read from here
DB="$HOME/logs/peer_report"
TOP=5
HISTORY="$DB/history.txt"                 # one line per report: time, peers, countries, providers
NOW=$(date +%s)

die() { echo "Error: $1" >&2; exit 1; }
for c in docker jq curl awk tar sha256sum; do command -v $c >/dev/null || die "$c is missing"; done
mkdir -p "$DB"

# Lookup tables: downloaded once (about 33 MB), checked, then kept
get_db() { # package version sha256 file
  [ -s "$DB/$4" ] && return 0
  echo "First run: downloading $4 ..." >&2
  local t; t=$(mktemp -d) || return 1
  curl -fsS -m 300 "https://registry.npmjs.org/@ip-location-db/$1/-/$1-$2.tgz" -o "$t/a.tgz" \
    && [ "$(sha256sum "$t/a.tgz" | cut -d' ' -f1)" = "$3" ] \
    && tar xzf "$t/a.tgz" -C "$t" "package/$4" && mv "$t/package/$4" "$DB/$4"
  local r=$?; rm -rf "$t"; return $r
}
get_db dbip-country 2.3.2026060120 78a6009a9c18434e6b690d703431241900d6127ddcd7c26ed48852549ee0df4f dbip-country-ipv4-num.csv || die "could not download the country table"
get_db asn 2.3.2026061719 b9425daf2f011c28f8586685d4f89166e77627e2c15fd93c6262c3e2dead6153 asn-ipv4-num.csv || die "could not download the provider table"

PEERS=$(timeout 30 docker exec "$BITCOIN_CONTAINER" bitcoin-cli -datadir=/data/bitcoin -rpcport="$BITCOIN_RPC_PORT" getpeerinfo 2>/dev/null) || die "the node did not answer"
jq -e 'type == "array"' >/dev/null 2>&1 <<<"$PEERS" || die "unexpected answer from the node"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# number, direction and address of each IPv4 peer, sorted by address
jq -r '.[] | select(.network == "ipv4" or .network == "not_publicly_routable") | "\(.addr) \(if .inbound then "in" else "out" end) \(.id)"' <<<"$PEERS" \
  | awk '{split($1,p,":"); if (split(p[1],o,".")!=4) next
      l=(o[1]==10||o[1]==127||(o[1]==172&&o[2]>=16&&o[2]<=31)||(o[1]==192&&o[2]==168)||(o[1]==100&&o[2]>=64&&o[2]<=127))
      printf "%.0f %s %s %s\n", o[1]*16777216+o[2]*65536+o[3]*256+o[4], $2, l?"local":"public", $3}' | sort -n > "$T/ip"

# Walk the sorted table and the sorted peers together
lookup() { awk -F, 'NR==FNR{split($0,a," "); n++; ip[n]=a[1]+0; next} FNR==1{i=1}
  {while(i<=n&&ip[i]<$1+0){print "?"; i++} if(i>n)exit
   if(ip[i]<=$2+0){v=$0; sub(/^[0-9]+,[0-9]+,/,"",v); while(i<=n&&ip[i]<=$2+0){print v; i++}}}
  END{while(i<=n){print "?"; i++}}' "$T/ip" "$1"; }
if [ -s "$T/ip" ]; then
  lookup "$DB/dbip-country-ipv4-num.csv" > "$T/cc"; lookup "$DB/asn-ipv4-num.csv" | tr -d '"`\\' > "$T/as"
else : > "$T/cc"; : > "$T/as"; fi
paste -d'|' "$T/ip" "$T/cc" "$T/as" | tr ' ' '\1' | awk -F'|' '{split($1,a,"\001"); gsub(/\001/," ",$3); print a[2] "|" a[3] "|" $2 "|" $3 "|" a[4]}' > "$T/all"

# Who announced each new block first. Peer numbers start again when the node restarts, so look no further back than that
UP=$(timeout 30 docker exec "$BITCOIN_CONTAINER" bitcoin-cli -datadir=/data/bitcoin -rpcport="$BITCOIN_RPC_PORT" uptime 2>/dev/null) || UP=""
[[ "$UP" =~ ^[0-9]+$ ]] || UP=0
SPAN=$(( UP < 86400 ? UP : 86400 ))
: > "$T/first"
if [ "$SPAN" -gt 0 ]; then
  timeout 120 docker logs --since "$((NOW - SPAN))" "$BITCOIN_CONTAINER" 2>&1 | grep -aE 'Saw new (cmpctblock )?header hash=[0-9a-f]{64}' \
    | awk '{h=p=""; for(i=1;i<=NF;i++){if($i~/^hash=/)h=$i; if($i~/^peer=[0-9]+/){p=$i; gsub(/[^0-9]/,"",p)}} if(h!=""&&!(h in s)){s[h]=1; print (p==""?"?":p)}}' > "$T/first" || true
fi
jq -r '.[] | "\(.id) \(.network) \(.minping // "x")"' <<<"$PEERS" > "$T/peer"
# The latest report at least 20 hours old, or else the oldest one
PREV=""
[ -s "$HISTORY" ] && PREV=$(awk -v n="$NOW" 'NF==4{if(!f)f=$0; if($1<=n-72000)g=$0} END{print g?g:f}' "$HISTORY")
[ -n "$PREV" ] && PREV="$PREV $(date -u -d "@${PREV%% *}" '+%d_%b_%H:%M')"
CLEAR='(.network=="ipv4" or .network=="ipv6")'
PING=$(jq -r "[.[] | select($CLEAR) | .minping // empty] | sort | if length == 0 then \"n/a\" else \"\\(.[length/2|floor] * 1000 | round)ms\" end" <<<"$PEERS")
ENC=$(jq '[.[] | select(.transport_protocol_type == "v2")] | length' <<<"$PEERS")
OLDEST=$(jq --argjson n "$NOW" 'if length == 0 then 0 else ([.[] | $n - .conntime] | max) end' <<<"$PEERS")

N() { jq "[.[] | select($1)] | length" <<<"$PEERS"; }
OUT=$(awk -F'|' -v prev="$PREV" -v ping="$PING" -v enc="$ENC" -v oldest="$OLDEST" -v span="$SPAN" -v pf="$T/peer" -v ff="$T/first" -v top="$TOP" -v total="$(N true)" -v inb="$(N .inbound)" -v v4="$(N '.network=="ipv4"')" -v v6="$(N '.network=="ipv6"')" \
  -v tor="$(N '.network=="onion"')" -v i2p="$(N '.network=="i2p"')" -v cj="$(N '.network=="cjdns"')" '
function flag(c,  i,j){if(c!~/^[A-Z][A-Z]$/)return "🏳"; i=index(L,substr(c,1,1)); j=index(L,substr(c,2,1)); return sprintf("\360\237\207%c\360\237\207%c",165+i,165+j)}
function row(lab,n){printf "%-17s %3d\n",lab,n}
function short(x){gsub(/[,.]? *(Inc|LLC|L\.L\.C|Ltd|Limited|GmbH|B\.V|SAS|S\.A\.S|S\.A|SA|AB|Oy|AG|plc|PLC|Corporation|Corp)\.?$/,"",x); x=substr(x,1,17); sub(/[ ,.-]+$/,"",x); return x}
function diff(a,b){return a==b?"same":sprintf("%+d",a-b)}
function ago(s){return s>=86400?int(s/86400) "d " int(s%86400/3600) "h":s>=3600?int(s/3600) "h " int(s%3600/60) "m":int(s/60) "m"}
function pct(a,b){return b?int(100*a/b+0.5) "%":"n/a"}
function ranked(A,O,  k,n,i,j,x){n=0; for(k in A)O[++n]=k
  for(i=2;i<=n;i++){x=O[i]; for(j=i-1;j>0&&(A[O[j]]<A[x]||(A[O[j]]==A[x]&&O[j]>x));j--)O[j+1]=O[j]; O[j+1]=x} return n}
BEGIN{L="ABCDEFGHIJKLMNOPQRSTUVWXYZ"
 m=split("US=United States,DE=Germany,GB=United Kingdom,FR=France,NL=Netherlands,CA=Canada,FI=Finland,CH=Switzerland,SE=Sweden,NO=Norway,DK=Denmark,IE=Ireland,BE=Belgium,AT=Austria,IT=Italy,ES=Spain,PT=Portugal,PL=Poland,CZ=Czechia,RO=Romania,BG=Bulgaria,HU=Hungary,GR=Greece,UA=Ukraine,RU=Russia,LT=Lithuania,LV=Latvia,EE=Estonia,TR=Turkey,IL=Israel,AE=UAE,IN=India,SG=Singapore,JP=Japan,KR=South Korea,CN=China,HK=Hong Kong,TW=Taiwan,TH=Thailand,VN=Vietnam,ID=Indonesia,MY=Malaysia,AU=Australia,NZ=New Zealand,BR=Brazil,AR=Argentina,MX=Mexico,CL=Chile,CO=Colombia,ZA=South Africa,NG=Nigeria,LU=Luxembourg,IS=Iceland,SK=Slovakia,SI=Slovenia,HR=Croatia,RS=Serbia,MD=Moldova",z,",")
 for(i=1;i<=m;i++)nm[substr(z[i],1,2)]=substr(z[i],4)}
$2=="local"{lab[$5]="🏠 Local"; next}
{x=$4; sub(/^[0-9]+,/,"",x); lab[$5]=flag($3) " " ((x==""||x=="?")?"not found":short(x))}
{pub++; if($1=="out")oc++; if($3=="?"||$3=="")uc++; else C[$3]++
 if($4=="?"||$4=="")ua++; else {k=$4; as=k; sub(/,.*/,"",as); sub(/^[0-9]+,/,"",k); P[as]++; pn[as]=short(k); if($1=="out"){on++; if(!(as in OP)){OP[as]=1; ou++}}}}
END{l="──────────────"
 printf "%-18s  %3d\n","🌍 Peers:",total; row("   Inbound:",inb); row("   Outbound:",total-inb); print l
 print "🔌 NETWORK"; row("Clearnet",v4+v6); row("Tor",tor); row("I2P",i2p); if(cj)row("CJDNS",cj)
 o=total-v4-v6-tor-i2p-cj; if(o>0)row("Local/other",o); print l
 n=ranked(C,Q); print "🗺 COUNTRY (" n ")"
 for(i=1;i<=n&&i<=top;i++)printf "%s %-14s %3d\n",flag(Q[i]),(Q[i] in nm)?nm[Q[i]]:Q[i],C[Q[i]]
 if(n>top){s=0; for(i=top+1;i<=n;i++)s+=C[Q[i]]; printf "   %-15s%3d\n","Other countries",s}
 if(uc)printf "   %-14s %3d\n","Not found",uc; print l
 k=ranked(P,R); print "🏢 INTERNET COMPANY (" k ")"
 for(i=1;i<=k&&i<=top;i++)printf "%-17s %3d\n",pn[R[i]],P[R[i]]
 if(k>top){s=0; for(i=top+1;i<=k;i++)s+=P[R[i]]; printf "%-17s %3d\n","Other companies",s}
 if(ua)printf "%-17s %3d\n","Not found",ua; print l
 print "🧭 DIVERSITY"
 if(n)print "Top country:  " pct(C[Q[1]],pub) "\n  " ((Q[1] in nm)?nm[Q[1]]:Q[1]); if(k)print "Top company:  " pct(P[R[1]],pub) "\n  " pn[R[1]]
 ob=total-inb; print "Outbound:     " ob; print "  Clearnet:   " oc+0; print "  Tor/I2P:    " ob-oc
 if(on)print "Different companies: " ou " of " on (ou==on?" ✅":" ⚠️"); if(oc>on)print "  Company not found: " oc-on; print l
 print "🔗 CONNECTIONS"; print "Typical ping:  " ping; print "Encrypted:     " enc " of " total; print "Longest here:  " ago(oldest)
 while((getline ln < pf)>0){split(ln,q," "); here[q[1]]=1; pg[q[1]]=q[3]; if(q[2]=="onion")lab[q[1]]="🧅 Tor"; else if(q[2]=="i2p")lab[q[1]]="🧄 I2P"; else if(!(q[1] in lab))lab[q[1]]="🏳 " q[2]}
 while((getline ln < ff)>0){bl++; if(ln=="?")unk++; else if(ln in here)F[ln]++; else gone++}
 print l; print "📦 FIRST WITH BLOCKS"; print "Last " (span==86400?"24h":ago(span)) ": " bl+0 " blocks"
 f=ranked(F,G); for(i=1;i<=f&&i<=top;i++){e=lab[G[i]]; j=index(e," "); printf "%s %-14.14s %5s %3d\n",substr(e,1,j-1),substr(e,j+1),pg[G[i]]=="x"?"-":int(pg[G[i]]*1000+0.5) "ms",F[G[i]]}
 if(f>top){s=0; for(i=top+1;i<=f;i++)s+=F[G[i]]; printf "   %-14s %5s %3d\n","Other peers","",s}
 if(gone)printf "   %-14s %5s %3d\n","No longer here","",gone; if(unk)printf "   %-14s %5s %3d\n","Not recorded","",unk
 if(split(prev,h," ")==5){gsub(/_/," ",h[5]); print l; print "📈 SINCE " h[5]; print "Peers:     " total "  (" diff(total,h[2]) ")"; print "Countries: " n "  (" diff(n,h[3]) ")"; print "Companies: " k "  (" diff(k,h[4]) ")"}
 print "@@ " total " " n " " k}' "$T/all")
MSG=$(sed '/^@@ /d' <<<"$OUT"); STATS=$(sed -n 's/^@@ //p' <<<"$OUT")
[ -n "$STATS" ] || die "could not build the report"
echo "$MSG"
echo "$NOW $STATS" >> "$HISTORY"
if [ "$(wc -l < "$HISTORY")" -gt 500 ]; then tail -n 400 "$HISTORY" > "$T/h" && cat "$T/h" > "$HISTORY"; fi

# Screen only: software, from the name each peer gives itself (it can say anything, so only known names are shown)
echo "──────────────"; echo "💻 SOFTWARE (as they report it)"
jq -r '.[].subver' <<<"$PEERS" | awk '
  /[Kk]nots/{c["Knots"]++;next}
  /^\/Satoshi:0\.[0-9]+/{c["Core before 22"]++;next}
  /^\/Satoshi:[0-9]+\.[0-9.]+(\([^)]*\))?\/$/{v=$0; sub(/^\/Satoshi:/,"",v); sub(/\..*/,"",v); c["Core " v]++;next}
  /[Bb]itcoinj|[Ww]allet/{c["Wallets"]++;next} {c["Other"]++} END{for(k in c)printf "%-16s %3d\n",k,c[k]}' | sort -k1,1 -k2,2nr
echo "──────────────"

[ "${1:-}" = "screen" ] && exit 0
cred() { sed -n "s/^TELEGRAM_$1=\"\(.*\)\"/\1/p" "$CREDS_FILE" 2>/dev/null; }
ID=$(cred CHAT_ID); TOK=$(cred BOT_TOKEN)
{ [ -n "$ID" ] && [ -n "$TOK" ]; } || die "no Telegram details in $CREDS_FILE (shown on screen only)"
TXT=$(printf '👥 *Peer Report*\n```\n%s\n```\n🕒 *Time:* %s' "$MSG" "$(date -u '+%H:%M UTC, %a %b %d %Y')")
CODE=$(curl -s -m 20 -o /dev/null -w '%{http_code}' "https://api.telegram.org/bot$TOK/sendMessage" -d chat_id="$ID" -d parse_mode=MarkdownV2 --data-urlencode text="$TXT")
if [ "$CODE" = 200 ]; then echo "Sent to Telegram"; else die "Telegram refused the message (code $CODE)"; fi
