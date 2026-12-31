#!/bin/bash
# Peer report: how many peers your Bitcoin node has, on which networks, in which countries and with which providers
# v2 (31 Dec 2026): changes since the last report, connection quality, who announced new blocks first (last 24 hours),
#                   and, on screen only, the software the peers run
# v3 (31 Dec 2026): clearer wording: inbound and outbound, the top country and internet company named
# v4 (31 Dec 2026): corrected company table, refreshed monthly; remembers peers that have left, so their blocks can be named;
#                   lists say what they count
# Crafted by @chiefb_sol vibecoding with Claude
# Peer addresses are looked up on this machine and are never shown or sent anywhere. Country data by DB-IP.com (CC BY 4.0)
# Company data by ip-location-db (origin-asn, PDDL). Tables: https://github.com/sapics/ip-location-db
# Use: ./peer_reportv4.sh            screen and Telegram
#      ./peer_reportv4.sh screen     screen only
#      ./peer_reportv4.sh remember   no report: note the company and country of new peers (run it every 30 minutes)
#      ./peer_reportv4.sh compare    no report: how company names differ from the table used by v1 to v3
set -uo pipefail
export LC_ALL=C
BITCOIN_CONTAINER="bitcoin_app_1"
BITCOIN_RPC_PORT=8332
CREDS_FILE="$HOME/peer_report_telegram.conf"   # Telegram details; if there is no such file, block_delayv10.sh is used
[ -f "$CREDS_FILE" ] || CREDS_FILE="$HOME/block_delayv10.sh"
DB="$HOME/logs/peer_report"
TOP=5
HISTORY="$DB/history.txt"                 # one line per report: time, peers, countries, providers
MEMORY="$DB/peers.txt"                    # node start, peer number, last seen, label. No addresses
TABLE_DAYS=30                             # look for newer tables after this many days
MODE="${1:-}"
NOW=$(date +%s)

die() { echo "Error: $1" >&2; exit 1; }
for c in docker jq curl awk tar sha256sum; do command -v $c >/dev/null || die "$c is missing"; done
case "$MODE" in ""|screen|remember|compare) ;; *) die "unknown option $MODE (use screen, remember or compare)";; esac
mkdir -p "$DB"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# Lookup tables: downloaded once, checked, then refreshed about once a month. A failed refresh keeps the table already here
RELEASE="https://github.com/sapics/ip-location-db/releases/download"
get_db() { # file, least number of lines, what 8.8.8.8 must be, what 1.1.1.1 must be
  local f="$DB/$1" n="$T/new.csv" sum why
  [ -s "$f" ] && { [ "$MODE" = remember ] || [ -z "$(find "$f" -mtime +$TABLE_DAYS)" ]; } && return 0
  [ "$MODE" = remember ] && return 1
  echo "Downloading $1 ..." >&2
  sum=$(curl -fsSL -m 60 "$RELEASE/checksum/$1.sha256" | grep -oiE '[0-9a-f]{64}' | head -1 | tr 'A-F' 'a-f')
  if [ -z "$sum" ]; then why="no checksum"
  elif ! curl -fsSL -m 600 "$RELEASE/latest/$1" -o "$n"; then why="the download failed"
  elif [ "$(sha256sum "$n" | cut -d' ' -f1)" != "$sum" ]; then why="the checksum does not match"
  elif ! awk -F, -v least="$2" -v g="$3" -v c="$4" '
      function has(x){return $1+0<=x&&$2+0>=x}
      {sub(/\r$/,"")} $1!~/^[0-9]+$/||$2!~/^[0-9]+$/||NF<3||$1+0<from||$2+0<$1+0{bad=1; exit}
      {if(NR>1&&$1+0<=last)over++; from=$1+0; last=$2+0} has(134744072)&&$3==g{a=1} has(16843009)&&$3==c{b=1}
      END{exit !(!bad&&NR>=least&&over<=NR/1000&&last>3700000000&&a&&(b||c==""))}' "$n"; then why="unexpected content, starting: $(head -1 "$n" | cut -c1-80)"
  else touch "$n"; mv "$n" "$f"; return 0; fi
  rm -f "$n"; echo "Could not get a new $1: $why" >&2
  [ -s "$f" ] && { echo "Using the copy already here" >&2; return 0; }
  return 1
}
CDB="$DB/dbip-country-ipv4-num.csv"; ADB="$DB/origin-asn-ipv4-num.csv"; OLD="$DB/asn-ipv4-num.csv"; NOTE=""
get_db dbip-country-ipv4-num.csv 100000 US "" || die "no country table yet (run a report first, or the download failed)"
if ! get_db origin-asn-ipv4-num.csv 100000 15169 13335; then
  [ -s "$OLD" ] || die "no company table yet (run a report first, or the download failed)"
  ADB="$OLD"; NOTE="Old company table in use"
  [ "$MODE" = remember ] || echo "Using the old company table" >&2
fi

PEERS=$(timeout 30 docker exec "$BITCOIN_CONTAINER" bitcoin-cli -datadir=/data/bitcoin -rpcport="$BITCOIN_RPC_PORT" getpeerinfo 2>/dev/null) || die "the node did not answer"
jq -e 'type == "array"' >/dev/null 2>&1 <<<"$PEERS" || die "unexpected answer from the node"

# Peer numbers only mean something until the node restarts, so the memory is tied to the time the node started
UP=$(timeout 30 docker exec "$BITCOIN_CONTAINER" bitcoin-cli -datadir=/data/bitcoin -rpcport="$BITCOIN_RPC_PORT" uptime 2>/dev/null) || UP=""
[[ "$UP" =~ ^[0-9]+$ ]] || UP=0
START=$(( $(date +%s) - UP ))
command -v flock >/dev/null && { exec 9>"$DB/.lock"; flock -w 60 9 || die "another run is still busy"; }
: > "$T/known"
[ "$UP" -gt 0 ] && [ -s "$MEMORY" ] && awk -F'|' -v s="$START" -v n="$NOW" 'NF==4&&$1-s<=300&&s-$1<=300&&$3>n-172800{print $2 "|" $3 "|" $4}' "$MEMORY" > "$T/known"

# number, direction and address of each IPv4 peer, sorted by address
jq -r '.[] | select(.network == "ipv4" or .network == "not_publicly_routable") | "\(.addr) \(if .inbound then "in" else "out" end) \(.id)"' <<<"$PEERS" \
  | awk '{split($1,p,":"); if (split(p[1],o,".")!=4) next
      l=(o[1]==10||o[1]==127||(o[1]==172&&o[2]>=16&&o[2]<=31)||(o[1]==192&&o[2]==168)||(o[1]==100&&o[2]>=64&&o[2]<=127))
      printf "%.0f %s %s %s\n", o[1]*16777216+o[2]*65536+o[3]*256+o[4], $2, l?"local":"public", $3}' | sort -n > "$T/ip"
# When only remembering, look up new peers and no others
[ "$MODE" = remember ] && { awk 'NR==FNR{split($0,a,"|"); k[a[1]]=1; next} !($4 in k)' "$T/known" "$T/ip" > "$T/ip2"; mv "$T/ip2" "$T/ip"; }

# Walk the sorted table and the sorted peers together
lookup() { awk -F, 'NR==FNR{split($0,a," "); n++; ip[n]=a[1]+0; next} FNR==1{i=1}
  {while(i<=n&&ip[i]<$1+0){print "?"; i++} if(i>n)exit
   if(ip[i]<=$2+0){v=$0; sub(/\r$/,"",v); sub(/^[0-9]+,[0-9]+,/,"",v); while(i<=n&&ip[i]<=$2+0){print v; i++}}}
  END{while(i<=n){print "?"; i++}}' "$T/ip" "$1"; }
if [ -s "$T/ip" ]; then
  lookup "$CDB" > "$T/cc"; lookup "$ADB" | tr -d '"`\\|' > "$T/as"
else : > "$T/cc"; : > "$T/as"; fi
paste -d'|' "$T/ip" "$T/cc" "$T/as" | tr ' ' '\1' | awk -F'|' '{split($1,a,"\001"); gsub(/\001/," ",$3); print a[2] "|" a[3] "|" $2 "|" $3 "|" a[4]}' > "$T/all"
jq -r '.[] | "\(.id) \(.network) \(.minping // "x")"' <<<"$PEERS" > "$T/peer"

# Shared by the parts below: country flags and short company names
FUNCS='
function flag(c,  i,j){if(c!~/^[A-Z][A-Z]$/)return "🏳"; i=index(L,substr(c,1,1)); j=index(L,substr(c,2,1)); return sprintf("\360\237\207%c\360\237\207%c",165+i,165+j)}
function short(x,  a,b){gsub(/_/," ",x); sub(/^Tencent Building.*/,"Tencent",x)
  if(match(x,/^[A-Z0-9]+-[A-Z0-9-]+ /)){a=substr(x,1,index(x,"-")-1); b=substr(x,RLENGTH+1); if(toupper(substr(b,1,length(a)))==a)x=b}  # "DIGI-ES DIGI SPAIN" is DIGI SPAIN
  gsub(/[,.]? *(Inc|LLC|L\.L\.C|Ltd|LTD|Limited|GmbH|B\.V|SAS|S\.A\.S|S\.A|SA|AB|Oy|AG|plc|PLC|Corporation|Corp)\.?$/,"",x); x=substr(x,1,17); sub(/[ ,.-]+$/,"",x); return x}
BEGIN{L="ABCDEFGHIJKLMNOPQRSTUVWXYZ"}'

if [ "$MODE" = compare ]; then
  [ -s "$OLD" ] && [ "$ADB" != "$OLD" ] || die "both company tables are needed to compare"
  lookup "$OLD" | tr -d '"`\\|' > "$T/as0"
  paste -d'|' "$T/ip" "$T/as0" "$T/as" | awk -F'|' "$FUNCS"'
    function num(x){sub(/,.*/,"",x); return x} function nam(x){sub(/^[0-9]+,/,"",x); return x=="?"||x==""?"not found":short(x)}
    $1~/ local /{next} {n++; if(num($2)==num($3)){s++; if(nam($2)!=nam($3))w[nam($2) " > " nam($3)]++} else d[nam($2) " > " nam($3)]++}
    END{print "Peers compared:         " n+0; print "Same company:           " s+0; print "Different company:      " n-s
      print "\nDifferent company (old > new):"; for(k in d)print "  " d[k] "  " k; print "\nSame company, name written differently (old > new):"; for(k in w)print "  " w[k] "  " k}'
  exit 0
fi

# Remember what each peer is, so that its blocks can still be named after it leaves
{ awk -F'|' "$FUNCS"'{x=$4; sub(/^[0-9]+,/,"",x); print $5 "|" ($2=="local"?"🏠 Local":flag($3) " " ((x==""||x=="?")?"Not found":short(x)))}' "$T/all"
  awk '$2=="onion"{print $1 "|🧅 Tor"} $2=="i2p"{print $1 "|🧄 I2P"} $2!="onion"&&$2!="i2p"&&$2!="ipv4"&&$2!="not_publicly_routable"{print $1 "|🏳 " $2}' "$T/peer"; } > "$T/labels"
awk -v n="$NOW" -v lf="$T/labels" -v kf="$T/known" '
  BEGIN{while((getline l < kf)>0){split(l,a,"|"); s[a[1]]=a[2]; t[a[1]]=a[3]} while((getline l < lf)>0){split(l,a,"|"); s[a[1]]=n; t[a[1]]=a[2]}}
  ($1 in t){s[$1]=n} END{for(k in t)print k "|" s[k] "|" t[k]}' "$T/peer" | sort -n > "$T/mem"
if [ "$UP" -gt 0 ]; then
  awk -v s="$START" '{print s "|" $0}' "$T/mem" > "$MEMORY.new" && mv "$MEMORY.new" "$MEMORY" || die "could not save the peer memory"
fi
[ "$MODE" = remember ] && exit 0


# Who announced each new block first. Peer numbers start again when the node restarts, so look no further back than that
SPAN=$(( UP < 86400 ? UP : 86400 ))
: > "$T/first"
if [ "$SPAN" -gt 0 ]; then
  timeout 120 docker logs --since "$((NOW - SPAN))" "$BITCOIN_CONTAINER" 2>&1 | grep -aE 'Saw new (cmpctblock )?header hash=[0-9a-f]{64}' \
    | awk '{h=p=""; for(i=1;i<=NF;i++){if($i~/^hash=/)h=$i; if($i~/^peer=[0-9]+/){p=$i; gsub(/[^0-9]/,"",p)}} if(h!=""&&!(h in s)){s[h]=1; print (p==""?"?":p)}}' > "$T/first" || true
fi
# The latest report at least 20 hours old, or else the oldest one
PREV=""
[ -s "$HISTORY" ] && PREV=$(awk -v n="$NOW" 'NF==4{if(!f)f=$0; if($1<=n-72000)g=$0} END{print g?g:f}' "$HISTORY")
[ -n "$PREV" ] && PREV="$PREV $(date -u -d "@${PREV%% *}" '+%d_%b_%H:%M')"
CLEAR='(.network=="ipv4" or .network=="ipv6")'
PING=$(jq -r "[.[] | select($CLEAR) | .minping // empty] | sort | if length == 0 then \"n/a\" else \"\\(.[length/2|floor] * 1000 | round)ms\" end" <<<"$PEERS")
ENC=$(jq '[.[] | select(.transport_protocol_type == "v2")] | length' <<<"$PEERS")
OLDEST=$(jq --argjson n "$NOW" 'if length == 0 then 0 else ([.[] | $n - .conntime] | max) end' <<<"$PEERS")

N() { jq "[.[] | select($1)] | length" <<<"$PEERS"; }
OUT=$(awk -F'|' -v prev="$PREV" -v ping="$PING" -v enc="$ENC" -v oldest="$OLDEST" -v span="$SPAN" -v pf="$T/peer" -v mf="$T/mem" -v note="$NOTE" -v ff="$T/first" -v top="$TOP" -v total="$(N true)" -v inb="$(N .inbound)" -v v4="$(N '.network=="ipv4"')" -v v6="$(N '.network=="ipv6"')" \
  -v tor="$(N '.network=="onion"')" -v i2p="$(N '.network=="i2p"')" -v cj="$(N '.network=="cjdns"')" "$FUNCS"'
function row(lab,n){printf "%-17s %3d\n",lab,n}
function diff(a,b){return a==b?"same":sprintf("%+d",a-b)}
function ago(s){return s>=86400?int(s/86400) "d " int(s%86400/3600) "h":s>=3600?int(s/3600) "h " int(s%3600/60) "m":int(s/60) "m"}
function pct(a,b){return b?int(100*a/b+0.5) "%":"n/a"}
function ranked(A,O,  k,n,i,j,x){n=0; for(k in A)O[++n]=k
  for(i=2;i<=n;i++){x=O[i]; for(j=i-1;j>0&&(A[O[j]]<A[x]||(A[O[j]]==A[x]&&O[j]>x));j--)O[j+1]=O[j]; O[j+1]=x} return n}
BEGIN{m=split("US=United States,DE=Germany,GB=United Kingdom,FR=France,NL=Netherlands,CA=Canada,FI=Finland,CH=Switzerland,SE=Sweden,NO=Norway,DK=Denmark,IE=Ireland,BE=Belgium,AT=Austria,IT=Italy,ES=Spain,PT=Portugal,PL=Poland,CZ=Czechia,RO=Romania,BG=Bulgaria,HU=Hungary,GR=Greece,UA=Ukraine,RU=Russia,LT=Lithuania,LV=Latvia,EE=Estonia,TR=Turkey,IL=Israel,AE=UAE,IN=India,SG=Singapore,JP=Japan,KR=South Korea,CN=China,HK=Hong Kong,TW=Taiwan,TH=Thailand,VN=Vietnam,ID=Indonesia,MY=Malaysia,AU=Australia,NZ=New Zealand,BR=Brazil,AR=Argentina,MX=Mexico,CL=Chile,CO=Colombia,ZA=South Africa,NG=Nigeria,LU=Luxembourg,IS=Iceland,SK=Slovakia,SI=Slovenia,HR=Croatia,RS=Serbia,MD=Moldova",z,",")
 for(i=1;i<=m;i++)nm[substr(z[i],1,2)]=substr(z[i],4)}
$2=="local"{next}
{pub++; if($1=="out")oc++; if($3=="?"||$3=="")uc++; else C[$3]++
 if($4=="?"||$4=="")ua++; else {k=$4; as=k; sub(/,.*/,"",as); sub(/^[0-9]+,/,"",k); P[as]++; pn[as]=short(k); if($1=="out"){on++; if(!(as in OP)){OP[as]=1; ou++}}}}
END{l="──────────────"
 printf "%-18s  %3d\n","🌍 Peers:",total; row("   Inbound:",inb); row("   Outbound:",total-inb); print l
 print "🔌 NETWORK"; row("Clearnet",v4+v6); row("Tor",tor); row("I2P",i2p); if(cj)row("CJDNS",cj)
 o=total-v4-v6-tor-i2p-cj; if(o>0)row("Local/other",o); print l
 n=ranked(C,Q); print "🗺 COUNTRY"; print n (n==1?" country":" countries") " in total"; if(n+uc)printf "\n%21s\n","Peers"
 for(i=1;i<=n&&i<=top;i++)printf "%s %-14s %3d\n",flag(Q[i]),(Q[i] in nm)?nm[Q[i]]:Q[i],C[Q[i]]
 if(n>top){s=0; for(i=top+1;i<=n;i++)s+=C[Q[i]]; printf "   %-14s %3d\n","All the rest",s}
 if(uc)printf "   %-14s %3d\n","Not found",uc; print l
 k=ranked(P,R); print "🏢 INTERNET COMPANY"; print k (k==1?" company":" companies") " in total"; if(k+ua)printf "\n%21s\n","Peers"
 for(i=1;i<=k&&i<=top;i++)printf "%-17s %3d\n",pn[R[i]],P[R[i]]
 if(k>top){s=0; for(i=top+1;i<=k;i++)s+=P[R[i]]; printf "%-17s %3d\n","All the rest",s}
 if(ua)printf "%-17s %3d\n","Not found",ua; print l
 print "🧭 DIVERSITY"
 if(n)print "Top country:  " pct(C[Q[1]],pub) "\n  " ((Q[1] in nm)?nm[Q[1]]:Q[1]); if(k)print "Top company:  " pct(P[R[1]],pub) "\n  " pn[R[1]]
 ob=total-inb; print "Outbound:     " ob; print "  Clearnet:   " oc+0; print "  Tor/I2P:    " ob-oc
 if(on)print "Different companies: " ou " of " on (ou==on?" ✅":" ⚠️"); if(oc>on)print "  Company not found: " oc-on; print l
 print "🔗 CONNECTIONS"; print "Typical ping:  " ping; print "Encrypted:     " enc " of " total; print "Longest here:  " ago(oldest)
 while((getline ln < pf)>0){split(ln,q," "); here[q[1]]=1}
 while((getline ln < mf)>0){split(ln,q,"|"); lab[q[1]]=q[3]}
 while((getline ln < ff)>0){bl++; if(ln=="?")unk++; else if(ln in lab)F[ln]++; else gone++}
 print l; print "📦 FIRST TO TELL US"; print "   ABOUT NEW BLOCKS"; print bl+0 (bl==1?" block":" blocks") " in " (span==86400?"24h":ago(span)); if(bl)printf "\n%21s\n","Blocks"
 f=ranked(F,G); for(i=1;i<=f&&i<=top;i++){e=lab[G[i]]; j=index(e," "); printf "%s %-14.14s %3d%s\n",substr(e,1,j-1),substr(e,j+1),F[G[i]],(G[i] in here)?"":" left"}
 if(f>top){s=0; for(i=top+1;i<=f;i++)s+=F[G[i]]; printf "   %-14s %3d\n","All the rest",s}
 if(gone)printf "   %-14s %3d\n","Left, unknown",gone; if(unk)printf "   %-14s %3d\n","Not recorded",unk
 if(split(prev,h," ")==5){gsub(/_/," ",h[5]); print l; print "📈 SINCE " h[5]; print "Peers:     " total "  (" diff(total,h[2]) ")"; print "Countries: " n "  (" diff(n,h[3]) ")"; print "Companies: " k "  (" diff(k,h[4]) ")"}
 if(note!=""){print l; print "⚠️ " note}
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

[ "$MODE" = "screen" ] && exit 0
cred() { sed -n "s/^TELEGRAM_$1=\"\(.*\)\"/\1/p" "$CREDS_FILE" 2>/dev/null; }
ID=$(cred CHAT_ID); TOK=$(cred BOT_TOKEN)
{ [ -n "$ID" ] && [ -n "$TOK" ]; } || die "no Telegram details in $CREDS_FILE (shown on screen only)"
TXT=$(printf '👥 *Peer Report*\n```\n%s\n```\n🕒 *Time:* %s' "$MSG" "$(date -u '+%H:%M UTC, %a %b %d %Y')")
CODE=$(curl -s -m 20 -o /dev/null -w '%{http_code}' "https://api.telegram.org/bot$TOK/sendMessage" -d chat_id="$ID" -d parse_mode=MarkdownV2 --data-urlencode text="$TXT")
if [ "$CODE" = 200 ]; then echo "Sent to Telegram"; else die "Telegram refused the message (code $CODE)"; fi
