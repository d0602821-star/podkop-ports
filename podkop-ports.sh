#!/bin/sh
# Podkop Ports 1.1 — OpenWrt ash. Сохранять в UTF-8 без BOM, строки LF.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
D=/etc/podkop-ports
P=/usr/bin/podkop
BIN=/usr/bin/podkop-ports
SELF=$D/pp
DB=$D/rules
NEXT=$D/draft
MARK='# PODKOP_PORTS_V1'
HOOK='    if [ -s /etc/podkop-ports/rules ] && [ -x /etc/podkop-ports/pp ]; then local pp_json; if pp_json=$(printf "%s\n" "$config" | /etc/podkop-ports/pp _hook) && [ -n "$pp_json" ]; then config="$pp_json"; else logger -t podkop-ports "Port rules not loaded. Check podkop-ports check."; fi; fi # PODKOP_PORTS_V1'
fail(){ echo "Ошибка. $*" >&2; exit 1; }
say(){ echo "$*" >&2; }
ask(){ printf '%s ' "$1" >&2; IFS= read -r answer || exit 1; }
yes(){ ask "$1 [да/нет]"; case "$answer" in да|Да|ДА|y|Y|yes|YES) return 0;; *) return 1;; esac; }
root(){ [ "$(id -u)" = 0 ] || fail 'Нужен root на OpenWrt.'; }
valid(){
 awk '
 function bad(s){print "Строка " NR ": " s > "/dev/stderr";exit 1}
 NF!=5 || $0!=($1 " " $2 " " $3 " " $4 " " $5) {bad("нужно 5 полей")}
 {
   if(split($1,a,/[.]/)!=4)bad("неверный IPv4")
   for(i=1;i<=4;i++)if(a[i]!~/^(0|[1-9][0-9]?[0-9]?)$/ || a[i]+0>255)bad("неверный IPv4")
   if(a[1]==0 || a[1]==127 || a[1]+0>=224)bad("нужен адрес устройства")
   if($2!="tcp" && $2!="udp")bad("только tcp или udp")
   if($3!="src" && $3!="dst")bad("порт src или dst")
   if($4!~/^[1-9][0-9]*$/ || length($4)>5 || $4+0>65535)bad("порт 1–65535")
   if($5!~/^[A-Za-z0-9_]+$/ || length($5)>128)bad("неверное имя секции")
   if(seen[$1,$2,$3,$4]++)bad("повтор IP, протокола, стороны и порта")
   if(NR>100)bad("поддерживается до 100 правил")
 }' "$1"
}
# jq получает только проверенные данные. Теги секций совпадают с get_outbound_tag_by_section.
render(){
 local src="$1" chain="$2" base="$3" tmp="$4"
 valid "$src" || return 1
 jq -ce --rawfile lines "$src" '
  [.outbounds[]?.tag] as $tags |
  [$lines | split("\n")[] | select(length>0) | split(" ") |
    . as $r | ($r[4]+"-out") as $tag | select($tags | index($tag)) |
    {action:"route",inbound:"tproxy-in",source_ip_cidr:$r[0],network:$r[1],outbound:$tag}
    + (if $r[2]=="src" then {source_port:($r[3]|tonumber)} else {port:($r[3]|tonumber)} end)
  ]' "$base" >"$tmp/add.json" || return 1
 local n expected
 n=$(jq length "$tmp/add.json") || return 1
 expected=$(awk 'END{print NR+0}' "$src")
 if [ "$n" != "$expected" ];then
    if [ "$chain" != pp_ports ];then say 'У секции отсутствует выход в sing-box. Проверьте конфигурацию Podkop.';return 1;fi
    logger -t podkop-ports 'Skipped unavailable outbound(s). Run podkop-ports check.'
 fi
 jq -ce --slurpfile rules "$tmp/add.json" '.route.rules = ((.route.rules // []) + $rules[0])' "$base" >"$tmp/out.json" || return 1
 : >"$tmp/pp.nft"
 [ "$n" -gt 0 ] || return 0
 {
   echo "add chain inet PodkopTable $chain"
   echo "add rule inet PodkopTable $chain ct status dnat return"
   echo "add rule inet PodkopTable $chain ip daddr @localv4 return"
   echo "add rule inet PodkopTable $chain fib daddr type local return"
   jq -r --arg chain "$chain" '
     to_entries[] | (.key+1) as $i | .value |
     "add rule inet PodkopTable \($chain) ip saddr \(.source_ip_cidr) \(.network) \(if .source_port then "sport" else "dport" end) \(.source_port // .port) counter meta mark set 0x00100000 accept comment \"pp-\($i)\""
   ' "$tmp/add.json" || return 1
   echo "insert rule inet PodkopTable mangle iifname @interfaces meta mark 0 jump $chain comment \"pp-dispatch\""
 } >"$tmp/pp.nft"
}
tempdir(){
 T=$(mktemp -d /tmp/podkop-ports.XXXXXX) || fail 'Нет места в /tmp.'
 trap 'rm -f "$T"/base.json "$T"/out.json "$T"/add.json "$T"/pp.nft "$T"/generator "$T"/clean "$T"/rules "$T"/reload.log "$T"/sections "$T"/checked "$T"/before "$T"/actual "$T"/check.log; rmdir "$T" 2>/dev/null || :' EXIT
}
# Не запускать вручную. Вызов только из генератора, при каждом старте Podkop.
if [ "${1:-}" = _hook ];then
 tempdir
 cat >"$T/base.json"
 render "$DB" pp_ports "$T/base.json" "$T" || exit 1
 if [ -s "$T/pp.nft" ];then nft -f "$T/pp.nft" || exit 1;fi
 cat "$T/out.json"
 exit 0
fi
deps(){
 root
 local cmd
 for cmd in nft jq ash sing-box uci flock sha256sum setsid awk logger mktemp pidof readlink tr;do
   command -v "$cmd" >/dev/null || fail "Отсутствует $cmd."
 done
 [ -x "$P" ] && [ -f "$P" ] && [ ! -L "$P" ] || fail "Ожидается обычный файл $P."
 CFG=$(uci -q get podkop.settings.config_path || echo /etc/sing-box/config.json)
 [ -s "$CFG" ] || fail 'Сначала настройте и запустите Podkop.'
}
sections(){
 uci -q show podkop | awk -F= '/^podkop\.[A-Za-z0-9_]+=section$/{sub(/^podkop\./,"",$1);print $1}' |
 while read -r name;do
   kind=$(uci -q get "podkop.$name.connection_type" || :)
   case "$kind" in proxy|vpn) :;; *) continue;; esac
   proto=$(jq -r --arg x "$name-out" '.outbounds[]?|select(.tag==$x)|.type' "$CFG") || continue
   [ -n "$proto" ] || continue
   echo "$name $kind $proto"
 done
}
patch(){
 # Единственная точка подключения, после исключений и до секций.
 if grep -Fq "$MARK" "$P";then
   [ "$(grep -Fc "$MARK" "$P")" = 1 ] && grep -Fxq "$HOOK" "$P" || fail 'Неизвестная версия вставки. Автозамена отменена.'
 fi
 awk -v marker="$MARK" 'index($0,marker)==0' "$P" >"$T/clean"
 [ "$1" != remove ] || { cp "$T/clean" "$T/generator"; ash -n "$T/generator"; return; }
 for match in 'NFT_TABLE_NAME="PodkopTable"' 'NFT_INTERFACE_SET_NAME="interfaces"' 'NFT_LOCALV4_SET_NAME="localv4"' 'NFT_FAKEIP_MARK="0x00100000"' 'SB_TPROXY_INBOUND_TAG="tproxy-in"';do
   grep -Fxq "$match" /usr/lib/podkop/constants.sh || fail "Другая структура Podkop ($match)."
 done
 grep -Fq 'get_outbound_tag_by_section' "$P" || fail 'Не распознаны теги выходов.'
 PP_LINE="$HOOK" awk '
 /^sing_box_configure_route\(\) *\{/ {inside=1; starts++}
 inside && /config_list_foreach "settings" "routing_excluded_ips" exclude_source_ip_from_routing_handler/ {anchor=1}
 inside && /config_foreach include_source_ips_in_routing_handler "section"/ {if(!inserted)exit 2;done++}
 {print}
 inside && anchor && /^[[:space:]]*fi[[:space:]]*$/ {print ENVIRON["PP_LINE"];anchor=0;inserted++}
 /^}/ {inside=0}
 END{if(starts!=1 || inserted!=1 || done!=1)exit 2}' "$T/clean" >"$T/generator" || fail 'Несовместимый генератор Podkop. Файлы не изменены.'
 ash -n "$T/generator" || fail 'Ошибка синтаксиса генератора.'
}

check_rules(){
 valid "$T/rules" || fail 'Исправьте список.'
 [ -z "$(uci -q changes podkop)" ] || fail 'Сначала сохраните или отмените изменения Podkop в LuCI.'
 patch add
 nft list chain inet PodkopTable proxy >"$T/actual"
 for proto in tcp udp;do grep -q "$proto tproxy ip" "$T/actual" || fail "Нет TPROXY $proto.";done
 jq -e 'any(.inbounds[]; .tag=="tproxy-in" and .type=="tproxy")' "$CFG" >/dev/null || fail 'Нет tproxy-in.'
 sections >"$T/sections"
 while read -r ip proto side port name; do
   awk -v s="$name" '$1==s{ok=1} END{exit !ok}' "$T/sections" || fail "Секция недоступна: $name"
 done <"$T/rules"
 render "$T/rules" "pp_test_$$" "$CFG" "$T" || fail 'Ошибка сборки.'
 if [ -s "$T/pp.nft" ];then nft -c -f "$T/pp.nft" || fail 'Ошибка nftables.';fi
 sing-box check -c "$T/out.json" >"$T/check.log" 2>&1 || fail 'sing-box отклонил тестовый JSON.'
 say 'Проверка пройдена. Доступность удалённого сервера проверяется отдельно.'
}
show(){
 if [ -s "$1" ];then awk '{print NR ") " $1, toupper($2), ($3=="src"?"порт устройства":"порт назначения"), $4, "→", $5}' "$1";else echo 'Правил нет.';fi
}
stage(){
 if [ -f "$NEXT" ];then cp "$NEXT" "$T/rules";elif [ -f "$DB" ];then cp "$DB" "$T/rules";else : >"$T/rules";fi
}
save(){ cp "$T/rules" "$NEXT.tmp"; mv -f "$NEXT.tmp" "$NEXT"; say 'Черновик сохранён. Для включения выберите «Применить».'; }
add(){
 if [ "$#" = 0 ];then
   ask 'IPv4 устройства в локальной сети?'; ip=$answer
   ask 'Протокол TCP или UDP?'; proto=$answer
   ask 'Порт 1 — устройства (src), 2 — назначения (dst) [1]?'
   case "$answer" in 1|src|'') side=src;; 2|dst) side=dst;; *) fail 'Выберите 1 или 2.';; esac
   ask 'Номер порта (1–65535)?'; port=$answer
   sections >"$T/sections"
   [ -s "$T/sections" ] || fail 'Нет доступных секций.'
   awk '{print NR ") " $0}' "$T/sections"
   ask 'Номер секции?'
   case "$answer" in ''|*[!0-9]*) fail 'Введите номер.';; esac
   name=$(awk -v i="$answer" 'NR==i{print $1}' "$T/sections")
   [ -n "$name" ] || fail 'Нет такого номера.'
   set -- "$ip" "$proto" "$side" "$port" "$name"
 fi
 [ "$#" = 5 ] || fail 'Нужно IP tcp|udp src|dst ПОРТ СЕКЦИЯ'
 for value in "$@";do case "$value" in ''|*[!A-Za-z0-9_.]*) fail 'Недопустимый символ.';; esac;done
 printf '%s %s %s %s %s\n' "$1" "$(printf '%s' "$2"|tr A-Z a-z)" "$3" "$4" "$5" >>"$T/rules"
 check_rules
 show "$T/rules"
}
hash(){ sha256sum "$P"|awk '{print $1}'; }
replace(){
 cp -p "$1" "$2.pp-new"
 chmod "$3" "$2.pp-new"
 mv -f "$2.pp-new" "$2"
}
reload_pk(){ "$P" reload 8>&- >"$T/reload.log" 2>&1; }
verify(){
 pidof sing-box >/dev/null || return 1
 nft list chain inet PodkopTable proxy >/dev/null 2>&1 || return 1
 if [ ! -s "$DB" ];then ! nft list chain inet PodkopTable pp_ports >/dev/null 2>&1; return;fi
 nft list chain inet PodkopTable pp_ports >"$T/actual" 2>/dev/null || return 1
 [ "$(grep -c 'comment "pp-' "$T/actual")" = "$(jq length "$T/add.json")" ] || return 1
 nft list chain inet PodkopTable mangle | grep -q 'jump pp_ports' || return 1
 jq -e --slurpfile a "$T/add.json" '.route.rules as $all | all($a[0][]; . as $v | any($all[]; . == $v))' "$CFG" >/dev/null 2>&1
}
restore(){
 [ -f "$D/last/generator" ] && [ -f "$D/last/rules" ] || fail 'Нет копии.'
 replace "$D/last/generator" "$P" 755
 replace "$D/last/rules" "$DB" 600
 reload_pk || fail 'Копия возвращена. Проверьте запуск Podkop вручную.'
 rm -f "$D/last/hash" "$D/rolling"
 say 'Возвращён предыдущий генератор и список правил. Проверьте связь.'
}
undo(){
 [ "$(cat "$D/armed" 2>/dev/null)" = "$1" ] && mv "$D/armed" "$D/rolling" || exit 1
 restore
}
transaction(){
 say 'Будет перезапущен прокси. Работайте по SSH из LAN. После проверки связи введите OK в течение 75 секунд.'
 yes 'Применить изменения?' || exit 0
 [ "$(hash)" = "$before" ] || fail 'Генератор изменился. Повторите проверку.'
 mkdir -p "$D/last"
 rm -f "$D/last/hash"
 cp -p "$P" "$D/last/generator"
 cp "$DB" "$D/last/rules"
 token="$$-$(date +%s)"
 echo "$token" >"$D/armed"
 setsid sh -c 'i=0; while [ "$i" -lt 60 ];do sleep 3; [ "$(cat "$1/armed" 2>/dev/null)" = "$3" ] || exit 0; i=$((i+1)); done; exec "$2" _timer "$3"' sh "$D" "$SELF" "$token" 8>&- </dev/null >/dev/null 2>&1 &
 replace "$T/rules" "$DB" 600
 replace "$T/generator" "$P" 755
 if reload_pk;then
   i=0
   while [ "$i" -lt 15 ];do
     if verify;then
       say 'Правила загружены. Проверьте связь и введите OK для сохранения.'
       if IFS= read -r -t 75 answer && [ "$answer" = OK ];then
         [ "$(cat "$D/armed")" = "$token" ] || fail 'Время истекло.'
         hash >"$D/last/hash"
         mv "$D/armed" "$D/confirmed"
         rm -f "$NEXT"
         say 'Изменения сохранены.'
         return 0
       fi
       break
     fi
     sleep 1; i=$((i+1))
   done
 fi
 say 'Нет подтверждения или не прошла проверка. Выполняется откат.'
 undo "$token"
 exit 1
}
# Изменение адреса без передачи ссылки с паролем в аргументах процессов.
U=/etc/config/podkop
ipv4(){
 printf '%s\n' "$1" | awk -F '[.]' 'NR!=1 || NF!=4 {exit 1}
 {for(i=1;i<=4;i++)if($i!~/^(0|[1-9][0-9]?[0-9]?)$/ || $i+0>255)exit 1
 if($1==0 || $1==127 || $1>=224 || ($1==169 && $2==254))exit 1}'
}
read_url(){
 case "$1" in ''|*[!A-Za-z0-9_]*) return 1;; esac
 [ "$(uci -q get "podkop.$1.connection_type")" = proxy ] &&
 [ "$(uci -q get "podkop.$1.proxy_config_type")" = url ] || return 1
 url=$(uci -q get "podkop.$1.proxy_string") || return 1
 case "$url" in hysteria2://*@*|hy2://*@*|vless://*@*|trojan://*@*|tuic://*@*) :;; *) return 1;; esac
 case "$url" in *"'"*|*'\'*|*[[:space:]]*) return 1;; esac
 tailpart=${url#*@}
 old=${tailpart%%:*}
 case "$old" in ''|*[!A-Za-z0-9_.-]*) return 1;; esac
 rest=${tailpart#*:}
 port=${rest%%[/?#]*}
 case "$port" in ''|*[!0-9]*) return 1;; esac
 [ "$port" -gt 0 ] && [ "$port" -le 65535 ] || return 1
 jq -e --arg tag "$1-out" --arg host "$old" --argjson port "$port" 'any(.outbounds[]; .tag==$tag and .server==$host and .server_port==$port)' "$CFG" >/dev/null
}
isolated(){ uci -q -c "$T/config" -C "$T/overlay" -t "$T/delta" "$@"; }
stage_url(){
 [ -f "$U" ] && [ ! -L "$U" ] && [ -z "$(uci changes podkop)" ] || fail 'Проверьте конфигурацию и завершите изменения LuCI.'
 read_url "$section" || fail 'Нужна активная секция proxy с поддерживаемой URL-ссылкой.'
 [ "$old" != "$new" ] || fail 'Этот адрес уже установлен.'
 if ! ipv4 "$old";then
   printf '%s\n' "${url%%#*}" | grep -Eq '[?&]sni=[^&]+' || fail 'Для домена сначала задайте явный SNI в настройках секции.'
 fi
 mkdir "$T/config" "$T/overlay" "$T/delta"
 cp "$U" "$T/config/podkop"
 updated="${url%%@*}@$new:$rest"
 printf "set podkop.%s.proxy_string='%s'\ncommit podkop\n" "$section" "$updated" | isolated batch >/dev/null 2>&1 || fail 'Не удалось подготовить копию UCI.'
 [ "$(isolated get "podkop.$section.proxy_string")" = "$updated" ] || fail 'Ошибка проверки ссылки.'
 jq --arg tag "$section-out" --arg ip "$new" '(.outbounds[]|select(.tag==$tag).server)=$ip' "$CFG" >"$T/check.json"
 sing-box check -c "$T/check.json" >"$T/log" 2>&1 || fail 'sing-box отклонил адрес.'
 say "$section  $old → $new  (порт $port)"
 unset url updated rest tailpart
}
live_url(){
 pidof sing-box >/dev/null && nft list chain inet PodkopTable proxy >/dev/null 2>&1 &&
 jq -e --arg tag "$section-out" --arg ip "$new" 'any(.outbounds[]; .tag==$tag and .server==$ip)' "$CFG" >/dev/null
}
ep_start(){
 umask 077
 T=$(mktemp -d /tmp/pp-vps.XXXXXX)
 trap 'case "$T" in /tmp/pp-vps.??????) rm -rf "$T";; esac' EXIT
 CFG=/etc/sing-box/config.json
 if command -v uci >/dev/null;then CFG=$(uci -q get podkop.settings.config_path || echo /etc/sing-box/config.json);fi
 B=$D/endpoint
}
ep_lock(){
 mkdir -p "$B";chmod 700 "$B"
 exec 9>/var/lock/podkop-ports-vps.lock
 flock -n 9 || fail 'Уже идёт смена адреса.'
}
ep_prepare(){
 [ ! -e "$B/armed" ] && [ ! -e "$B/rolling" ] || fail 'Незавершённая операция. Проверьте откат.'
 mkdir "$T/before" "$T/after"
 : >"$T/files"
}
ep_file(){
 [ -f "$1" ] && [ ! -L "$1" ] || fail "Неподдерживаемый путь $1"
 f=${1##*/}
 cp -p "$1" "$T/before/$f"
 cp -p "$1" "$T/after/$f"
 echo "$1" >>"$T/files"
}
ep_copy(){
 while read -r dst;do
   cp -p "$1/${dst##*/}" "$dst.pp-vps" || return 1
   mv -f "$dst.pp-vps" "$dst" || return 1
 done <"$B/files"
}
ep_reload(){
 if grep -Fxq "$U" "$B/files";then
   /usr/bin/podkop reload 8>&- 9>&- >"$T/log" 2>&1 || return 1
 fi
}
ep_hash(){
 while read -r path;do sha256sum "$path" || return 1;done <"$B/files"
}
ep_restore(){
 [ "$(cat "$B/armed" 2>/dev/null)" = "$1" ] && mv "$B/armed" "$B/rolling" || exit 1
 ep_stop
 ep_copy "$B" || fail 'Ошибка восстановления файлов.'
 ep_reload || fail 'Проверьте запуск Podkop после возврата файлов.'
 ep_up || fail 'Проверьте запуск после возврата файлов.'
 rm -f "$B/hash" "$B/rolling"
 say 'Предыдущие файлы возвращены. Проверьте связь.'
}
ep_back(){
 if [ -e "$B/armed" ];then
   yes 'Применение прервано. Восстановить файлы?' || exit 0
   ep_restore "$(cat "$B/armed")"
   return
 fi
 if [ ! -e "$B/rolling" ];then
   [ -s "$B/hash" ] && sha256sum -c "$B/hash" >/dev/null 2>&1 || fail 'Копии нет или файлы изменились.'
 fi
 [ -z "$(uci changes podkop)" ] || fail 'Есть изменения в LuCI.'
 yes 'Вернуть предыдущие файлы и перезапустить затронутые службы?' || exit 0
 echo "back-$$" >"$B/armed"
 ep_restore "back-$$"
}
ep_apply(){
 say 'Используйте SSH из LAN. Закройте игру. Проверьте новый VPS и сертификат. Соединения прервутся.'
 yes 'Применить указанные изменения сейчас?' || exit 0
 [ -z "$(uci changes podkop)" ] || fail 'Изменения LuCI. Повторите.'
 rm -f "$B/hash"
 while read -r path;do
   f=${path##*/}
   cmp "$path" "$T/before/$f" >/dev/null || fail "Изменился $path"
   cp -p "$path" "$B/$f"
 done <"$T/files"
 cp "$T/files" "$B/files"
 token="$$-$(date +%s)"
 echo "$token" >"$B/armed"
 setsid sh -c 'i=0; while [ "$i" -lt 60 ];do sleep 3; [ "$(cat "$1/armed" 2>/dev/null)" = "$3" ] || exit 0; i=$((i+1)); done; exec "$2" _ep_timer "$3"' sh "$B" "$SELF" "$token" 8>&- 9>&- </dev/null >/dev/null 2>&1 &
 if ep_stop && ep_copy "$T/after" && ep_reload && ep_up && ep_verify;then
   say 'Проверьте трафик. Введите OK в течение 75 секунд для сохранения.'
   if IFS= read -r -t 75 answer && [ "$answer" = OK ];then
     [ "$(cat "$B/armed")" = "$token" ] || fail 'Таймер истёк.'
     ep_hash >"$B/hash"
     mv "$B/armed" "$B/confirmed"
     say 'Адрес сохранён.'
     return
   fi
 fi
 say 'Проверка или подтверждение не прошли. Откат.'
 ep_restore "$token"
 exit 1
}

ep_stop(){ :; }
ep_up(){ :; }
ep_verify(){
 i=0
 while [ "$i" -lt 15 ];do
   if live_url;then return 0;fi
   sleep 1;i=$((i+1))
 done
 return 1
}
servers(){
 sections | while read -r name kind type;do
   if read_url "$name";then
     echo "$name  $type  $old:$port"
   fi
 done
}
server(){
 if [ "$#" = 0 ];then
   servers >"$T/list"
   [ -s "$T/list" ] || fail 'Нет поддерживаемых URL-секций с активным выходом.'
   awk '{print NR ") " $0}' "$T/list"
   ask 'Номер секции?'
   case "$answer" in ''|*[!0-9]*) fail 'Введите номер.';; esac
   section=$(awk -v i="$answer" 'NR==i{print $1}' "$T/list")
   [ -n "$section" ] || fail 'Нет такой секции.'
   ask 'Новый IPv4 сервера?';new=$answer
 elif [ "$#" = 2 ];then section=$1;new=$2
 else fail 'Укажите имя секции и IPv4.';fi
 ipv4 "$new" || fail 'Проверьте IPv4.'
 ep_file "$U"
 stage_url
 if [ -f /etc/wz18/duo ] && [ -f /usr/sbin/wz18 ] && grep -Fxq "pl=$old" /usr/sbin/wz18 && grep -Fq "$section-out" /usr/sbin/wz18;then
   fail 'Адрес связан с резервным выходом GRE. Используйте warzone-gre.sh change для согласованной замены.'
 fi
 cat "$T/config/podkop" >"$T/after/podkop"
 if [ "$cmd" = server-test ];then say 'Проверка пройдена без изменения адреса.';return;fi
 ep_apply
}


root
cmd=${1:-menu}
[ "$#" = 0 ] || shift
if [ "$cmd" = _timer ];then tempdir; undo "$1"; exit;fi
case "$cmd" in
 _ep_timer) ep_start;ep_restore "$1";exit;;
 servers) deps;servers;exit;;
 server|server-test|server-back)
   if [ "$cmd" != server-back ];then deps;fi
   if [ "$cmd" != server-test ];then
     [ -x "$SELF" ] || fail 'Сначала установите скрипт.'
     exec 8>"$D/lock";flock -n 8 || fail 'Другая операция.'
     [ ! -e "$D/armed" ] && [ ! -e "$D/rolling" ] || fail 'Идёт применение правил.'
   fi
   ep_start
   if [ "$cmd" != server-test ];then ep_lock;fi
   if [ "$cmd" = server-back ];then ep_back;else ep_prepare;server "$@";fi
   exit;;
 menu)
   [ -x "$SELF" ] || fail "Установка: sh $0 install"
   while :;do
     echo
     echo 'Podkop Ports | 1 Добавить  2 Список  3 Удалить  4 Проверить'
     echo '5 Применить  6 Сбросить черновик  7 Статус  8 Откат'
     echo '9 Изменить IP сервера  10 Серверы  11 Откат IP  0 Выход'
     ask 'Выбор?'
     case "$answer" in
       1) "$SELF" add || :;; 2) "$SELF" list || :;;
       3) "$SELF" list || :; ask 'Номер из черновика (или основного списка, если черновика нет)?'; "$SELF" delete "$answer" || :;;
       4) "$SELF" check || :;; 5) "$SELF" apply || :;; 6) "$SELF" discard || :;;
       7) "$SELF" status || :;; 8) "$SELF" rollback || :;; 9) "$SELF" server || :;; 10) "$SELF" servers || :;; 11) "$SELF" server-back || :;; 0) exit;; *) say 'Выберите пункт меню.';;
     esac
   done;;
 check|test|sections|install) :;;
 *) [ -x "$SELF" ] || fail "Сначала sh $0 install";;
esac
tempdir
if [ "$cmd" != rollback ] && [ "$cmd" != uninstall ];then deps;fi
if [ "$cmd" = sections ];then sections;exit;fi
if [ "$cmd" = install ];then
 if [ -e "$BIN" ] || [ -L "$BIN" ];then [ "$(readlink "$BIN")" = "$SELF" ] || fail "Занято $BIN";fi
 [ ! -L "$D" ] || fail 'Недопустимый каталог.'
 mkdir -p "$D";chmod 700 "$D"
fi
if [ -d "$D" ];then
 exec 8>"$D/lock"
 flock -n 8 || fail 'Уже выполняется другая операция.'
 if [ "$cmd" = rollback ] && [ -s "$D/armed" ];then
   yes "Прервано применение. Вернуть копию?" || exit 0
   undo "$(cat "$D/armed")"; exit 0
 fi
 [ ! -e "$D/armed" ] || fail 'Ожидается подтверждение или автоматический откат.'
 if [ "$cmd" != rollback ];then [ ! -e "$D/rolling" ] || fail 'Проверьте откат.';fi
fi
stage
case "$cmd" in
 install)
   check_rules
   replace "$0" "$SELF" 700
   [ -f "$DB" ] || : >"$DB"
   [ -L "$BIN" ] || ln -s "$SELF" "$BIN"
   say 'Готово. Для открытия меню выполните podkop-ports. Маршруты не изменены.';;
 check) check_rules; show "$T/rules";;
 test) add "$@"; say 'Тест без сохранения.';;
 add) add "$@";save;;
 list|status)
   echo 'Сохранено';show "$DB"
   if [ -f "$NEXT" ];then echo 'Черновик';show "$NEXT";fi
   if [ "$cmd" = status ];then
     if grep -Fxq "$HOOK" "$P";then echo 'Вставка установлена.';else echo 'Вставки нет.';fi
     nft list chain inet PodkopTable pp_ports 2>/dev/null || echo 'Цепочки pp_ports нет.'
     if [ -s "$DB" ];then
       render "$DB" pp_status "$CFG" "$T" && verify && echo 'Правила найдены в nftables и sing-box.' || fail 'Сверьте секции и выполните check.'
     fi
   fi;;
 delete)
   case "${1:-}" in ''|*[!0-9]*) fail 'Укажите номер.';; esac
   [ "$1" -gt 0 ] && [ "$1" -le "$(awk 'END{print NR+0}' "$T/rules")" ] || fail 'Нет такого правила.'
   awk -v n="$1" 'NR!=n' "$T/rules" >"$T/checked";mv "$T/checked" "$T/rules";show "$T/rules";save;;
 discard) rm -f "$NEXT";say 'Черновик удалён.';;
 apply)
   before=$(hash)
   check_rules;show "$T/rules"
   if [ ! -s "$T/rules" ];then patch remove;fi
   transaction;;
 rollback)
   [ -f "$D/rolling" ] || { [ -s "$D/last/hash" ] && [ "$(hash)" = "$(cat "$D/last/hash")" ] || fail 'Нет подходящей копии или генератор уже изменился.'; }
   yes 'Вернуть предыдущую копию с перезапуском Podkop?' || exit 0
   restore;rm -f "$NEXT";;
 uninstall)
   if grep -Fq "$MARK" "$P" || [ -s "$DB" ];then
     before=$(hash);patch remove;: >"$T/rules";transaction
   fi
   if [ "$(readlink "$BIN" || :)" = "$SELF" ];then rm -f "$BIN";fi
   say "Вставка и команда отключены. Копии оставлены в $D.";;
 *) fail 'Команды: servers server-test server server-back install sections menu list add delete discard check test apply status rollback uninstall';;
esac
