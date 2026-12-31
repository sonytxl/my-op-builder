#!/bin/bash
echo "🚀 开始执行 MTK 7981/7986 (24.10/6.6) 纯净量产版编译前置任务..."

# 1. 修改默认 IP (通杀官方 1.1 和特定源码的 6.1，目标改为 51.1)
sed -i 's/192.168.1.1/192.168.51.1/g' package/base-files/files/bin/config_generate
sed -i 's/192.168.6.1/192.168.51.1/g' package/base-files/files/bin/config_generate

# 2. 防爆内存与全局提速编译参数
echo "📦 注入防爆内存与 Ccache 全局编译缓存优化..."
echo "CONFIG_RUST_USE_PREBUILT_HOST=y" >> .config
echo "CONFIG_DEVEL=y" >> .config
echo "CONFIG_CCACHE=y" >> .config

# 3. 终极大招：用动态注入脚本一并接管 主机名、时区 和 WiFi
echo "🛠️ 正在写入底层硬件配置脚本 (Hostname, Timezone, WiFi)..."
mkdir -p package/base-files/files/etc/uci-defaults

# 写入合并版的 99-ecom-gateway-setup 脚本
cat << "EOF" > package/base-files/files/etc/uci-defaults/99-ecom-gateway-setup
#!/bin/sh

# [A] 强行夺取主机名和时区控制权 (完美解决 6.6 内核下 sed 替换可能失效的问题)
uci set system.@system[0].hostname='Ecom-Gateway'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system

# [B] 动态接管并重写所有底层 WiFi 配置
if [ -f /etc/config/wireless ]; then
    # 修改 SSID 和密码
    for iface in $(uci show wireless | grep "=wifi-iface" | cut -d'.' -f2 | cut -d'=' -f1); do
        uci set wireless.${iface}.ssid='Ecom-WiFi'
        uci set wireless.${iface}.encryption='psk2'
        uci set wireless.${iface}.key='password'
    done
    # 激活所有被禁用的 WiFi 天线
    for radio in $(uci show wireless | grep "=wifi-device" | cut -d'.' -f2 | cut -d'=' -f1); do
        uci set wireless.${radio}.disabled='0'
    done
    uci commit wireless
    wifi reload
fi

# [C] 功成身退，自杀销毁 (保证只在刚刷机开机时执行一次)
rm -f /etc/uci-defaults/99-ecom-gateway-setup
exit 0
EOF

echo "✅ MTK 纯净底层环境准备完毕，完美对接官方 HomeProxy + Passwall 双引擎！"

# HomeProxy 修复: client.js 取了 hosts 纯对象, fwtool 需要 Hosts 实例(getIPHints)
HP_JS=$(find feeds package -path "*view/homeproxy/client.js" 2>/dev/null | head -1)
if [ -n "$HP_JS" ]; then
  sed -i -E 's/hosts ?= ?data\[2\]\?\.hosts/hosts=data[2]/' "$HP_JS"
  echo "HomeProxy getIPHints 补丁已打: $HP_JS"
fi

# 默认中文界面 (2026-12-18)
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/97-lang-zh <<'EOS'
#!/bin/sh
uci set luci.main.lang='zh_cn'
uci commit luci
exit 0
EOS
chmod +x package/base-files/files/etc/uci-defaults/97-lang-zh

# 三擎默认不自启, 需要时 LuCI 手动启动 (2026-12-19 省内存)
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/98-disable-proxies <<'EOS'
#!/bin/sh
for s in ; do [ -x /etc/init.d/$s ] && /etc/init.d/$s disable; done
exit 0
EOS
chmod +x package/base-files/files/etc/uci-defaults/98-disable-proxies

mkdir -p package/base-files/files/usr/bin
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
REPO="sonytxl/my-op-builder"
sysupgrade -b /root/backup-$(date +%Y%m%d).tar.gz
url=$(curl -s "https://api.github.com/repos/$REPO/releases?per_page=30" | grep browser_download_url | grep -i "$(cat /tmp/sysinfo/board_name | tr ',' '-').*sysupgrade" | head -1 | cut -d'"' -f4)
[ -z "$url" ] && { echo "未找到 MT7981 固件"; exit 1; }
curl -L -o /tmp/fw.bin "$url" || exit 1
sysupgrade -v /tmp/fw.bin
EOF2
chmod +x package/base-files/files/usr/bin/ecom-update

mkdir -p package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat > package/base-files/files/usr/lib/lua/luci/controller/ecom.lua <<'LUA'
module("luci.controller.ecom", package.seeall)
function index()
 entry({"admin","system","ecom_update"}, template("ecom/update"), "一键升级", 90)
 entry({"admin","system","ecom_update_run"}, call("run_update")).leaf=true
end
function run_update()
 luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
 luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
LUA
cat > package/base-files/files/usr/lib/lua/luci/view/ecom/update.htm <<'HTM'
<%+header%><h2>一键升级/备份</h2><p>自动备份配置后从 GitHub 拉取最新固件升级（镜像加速）。</p><a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>">开始升级</a><%+footer%>
HTM
# ===== ecom-update 进度版（覆盖上方旧版：查最新版→下载进度→校验→刷机，状态写 /tmp/ecom-update.status 供 LuCI 轮询；不动 WiFi）=====
mkdir -p package/base-files/files/usr/bin package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
PATTERN=$(cat /tmp/sysinfo/board_name 2>/dev/null | cut -d, -f2)
[ -n "$PATTERN" ] || PATTERN='mt7981'
STATUS=/tmp/ecom-update.status
MODE="$1"
VER=""
st() { printf '%s|%s|%s|%s\n' "$1" "$2" "$VER" "$3" > "$STATUS.tmp"; mv "$STATUS.tmp" "$STATUS"; echo "[$1 $2%] $3"; }
fail() { st error 0 "$1"; exit 1; }
mkdir /tmp/ecom-update.lock 2>/dev/null || { echo "升级/检查正在进行中"; exit 1; }
trap 'rm -rf /tmp/ecom-update.lock' EXIT
st check 5 "正在查询最新版本..."
curl -sL --connect-timeout 15 "https://api.github.com/repos/sonytxl/my-op-builder/releases?per_page=30" -o /tmp/ecom-releases.json || fail "查询最新版本失败（网络）"
set -- $(awk -v pat="$PATTERN" '/"tag_name":/ {gsub(/[\",]/,"",$2); tag=$2} /"size":/ {gsub(/,/,"",$2); size=$2} /"browser_download_url":/ {gsub(/"/,"",$2); if (tolower($2) ~ tolower(pat) && tolower($2) ~ /sysupgrade/) {print tag, size, $2; exit}}' /tmp/ecom-releases.json)
[ -n "$3" ] || fail "未找到匹配本机型的最新固件"
VER="$1"; TOTAL="$2"; URL="$3"; NAME=$(basename "$URL")
if [ "$MODE" = "check" ]; then st checked 0 "最新版本 $VER：$NAME（$((TOTAL/1048576)) MB），点开始升级刷机"; exit 0; fi
st backup 10 "最新版本 $VER，正在备份配置..."
sysupgrade -b "/root/backup-$(date +%Y%m%d).tar.gz" >/dev/null 2>&1
dl() {
  rm -f /tmp/fw.bin
  curl -L --connect-timeout 15 -o /tmp/fw.bin "$1" &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    sz=$(stat -c%s /tmp/fw.bin 2>/dev/null || echo 0)
    pct=10; [ "$TOTAL" -gt 0 ] 2>/dev/null && pct=$((10 + sz * 70 / TOTAL))
    [ $pct -gt 80 ] && pct=80
    st download $pct "正在下载 $NAME（$((sz/1048576))/$((TOTAL/1048576)) MB）"
    sleep 2
  done
  wait $pid
}
st download 10 "正在下载 $NAME..."
dl "https://gh-proxy.com/$URL" || dl "$URL" || fail "下载失败"
[ -s /tmp/fw.bin ] || fail "下载文件为空"
st verify 85 "下载完成，正在校验固件..."
sha256sum /tmp/fw.bin
sysupgrade -T /tmp/fw.bin || fail "校验失败：镜像与本机型不匹配，已中止"
st flash 95 "校验通过，正在刷机，请勿断电，设备将自动重启..."
sync; sleep 2
sysupgrade -v /tmp/fw.bin
fail "刷机命令未执行成功"
EOF2
chmod +x package/base-files/files/usr/bin/ecom-update
cat > package/base-files/files/usr/lib/lua/luci/controller/ecom.lua <<'LUA'
module("luci.controller.ecom", package.seeall)
function index()
  entry({"admin","system","ecom_update"}, template("ecom/update"), "一键升级", 90)
  entry({"admin","system","ecom_update_run"}, call("run_update")).leaf=true
  entry({"admin","system","ecom_update_check"}, call("check_update")).leaf=true
  entry({"admin","system","ecom_update_status"}, call("status")).leaf=true
end
function run_update()
  luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
  luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function check_update()
  luci.sys.call("/usr/bin/ecom-update check >/tmp/ecom-update.log 2>&1 &")
  luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function status()
  local f=io.open("/tmp/ecom-update.status","r")
  local s=f and f:read("*a") or "idle|0||尚未检查，先点检查最新版本"
  if f then f:close() end
  luci.http.prepare_content("text/plain; charset=utf-8")
  luci.http.write(s)
end
LUA
cat > package/base-files/files/usr/lib/lua/luci/view/ecom/update.htm <<'HTM'
<%+header%>
<h2>一键升级</h2>
<p>先检查最新版本，再开始升级；下载、校验、刷机进度实时显示，刷机时请勿断电。</p>
<p><a class="btn" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_check')%>">检查最新版本</a>
<a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>" onclick="return confirm('确认下载并刷入最新固件？')">开始升级</a></p>
<div style="border:1px solid #ccc;height:22px;max-width:640px"><div id="ecom-bar" style="background:#2a7;height:100%;width:0%"></div></div>
<p id="ecom-status">正在读取状态…</p>
<script>
function ecomPoll(){var x=new XMLHttpRequest();x.open('GET','<%=luci.dispatcher.build_url("admin/system/ecom_update_status")%>',true);x.onreadystatechange=function(){if(x.readyState==4&&x.status==200){var p=x.responseText.split('|');var pct=parseInt(p[1])||0;document.getElementById('ecom-bar').style.width=pct+'%';document.getElementById('ecom-status').textContent='阶段：'+p[0]+' 进度：'+pct+'%'+(p[2]?' 版本：'+p[2]:'')+' '+(p[3]||'');}};x.send();}
ecomPoll();setInterval(ecomPoll,2000);
</script>
<%+footer%>
HTM
# ===== ecom-update 手动地址版（覆盖上方进度版，同步 diy-ipq.sh 已实测实现；自动升级不变）=====
# 机型匹配修正：旧 PATTERN 只取 board_name 逗号后段（如 rax3000m-nand-mtk），会先命中同机型的
# initramfs/factory/bl31/preloader 等非 sysupgrade 资产；board_name 为空时 fallback 'mt7981'
# 还会命中 mt7981-ram-*-bl2.bin。改为 IPQ 同款 BOARD（逗号转下划线）+ '.*sysupgrade'：
# cmcc_rax3000m-nand-mtk / cmcc_xr30-nand / jcg_q30-pro / qihoo_360t7 / tplink_tl-xdr6088
# 各自只命中本机型 *-squashfs-sysupgrade.bin，MT7981 与 MT7986（tl-xdr6088）不会串包。
mkdir -p package/base-files/files/usr/bin package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
BOARD=$(cat /tmp/sysinfo/board_name 2>/dev/null | tr ',' '_')
PATTERN="${BOARD}.*sysupgrade"
STATUS=/tmp/ecom-update.status
MODE="$1"
MANUAL_URL="$2"
VER=""
TOTAL=0
st() { printf '%s|%s|%s|%s\n' "$1" "$2" "$VER" "$3" > "$STATUS.tmp"; mv "$STATUS.tmp" "$STATUS"; echo "$3"; }
fail() { st error 0 "$1"; exit 1; }
mkdir /tmp/ecom-update.lock 2>/dev/null || { echo "升级/检查正在进行中"; exit 1; }
trap 'rm -rf /tmp/ecom-update.lock' EXIT
dl() {
rm -f /tmp/fw.bin
curl -fL --connect-timeout 15 -o /tmp/fw.bin "$1" &
pid=$!
while kill -0 $pid 2>/dev/null; do
sz=$(stat -c%s /tmp/fw.bin 2>/dev/null || echo 0)
pct=10; [ "$TOTAL" -gt 0 ] 2>/dev/null && pct=$((10 + sz * 70 / TOTAL))
[ $pct -gt 80 ] && pct=80
st download $pct "正在下载 $NAME（$((sz/1048576))/$((TOTAL/1048576)) MB）"
sleep 2
done
wait $pid
}
if [ "$MODE" = "manual" ]; then
case "$MANUAL_URL" in http://*|https://*) ;; *) fail "手动地址无效：须为 http(s) 固件直链";; esac
NAME=$(basename "${MANUAL_URL%%\?*}")
LNAME=$(printf '%s' "$NAME" | tr 'A-Z' 'a-z')
case "$LNAME" in *.bin) ;; *) fail "手动地址无效：须为 sysupgrade .bin 固件";; esac
printf '%s' "$LNAME" | grep -qi "$PATTERN" || fail "手动固件与本机型不匹配（期望文件名含 $BOARD 且为 sysupgrade），已中止"
VER="手动地址"; TOTAL=0; URL="$MANUAL_URL"
else
st check 5 "正在查询最新版本..."
curl -sL --connect-timeout 15 "https://api.github.com/repos/sonytxl/my-op-builder/releases?per_page=30" -o /tmp/ecom-releases.json || fail "查询最新版本失败"
set -- $(awk -v pat="$PATTERN" '/"tag_name":/ {gsub(/[\",]/,"",$2); tag=$2} /"size":/ {gsub(/,/,"",$2); size=$2} /"browser_download_url":/ {gsub(/[\",]/,"",$2); if ($2 ~ pat) {print tag, size, $2; exit}}' /tmp/ecom-releases.json)
[ -n "$3" ] || fail "未找到匹配本机型的最新固件"
VER="$1"; TOTAL="$2"; URL="$3"; NAME=$(basename "$URL")
if [ "$MODE" = "check" ]; then st checked 0 "最新版本 $VER：$NAME（$((TOTAL/1048576)) MB），点开始升级刷机"; exit 0; fi
fi
st backup 10 "最新版本 $VER，正在备份配置..."
sysupgrade -b "/root/backup-$(date +%Y%m%d).tar.gz" >/dev/null 2>&1
st download 10 "正在下载 $NAME..."
if [ "$MODE" = "manual" ]; then dl "$URL" || fail "下载失败"; else dl "https://gh-proxy.com/$URL" || dl "$URL" || fail "下载失败"; fi
[ -s /tmp/fw.bin ] || fail "下载文件为空"
st verify 85 "下载完成，正在校验固件..."
sha256sum /tmp/fw.bin
sysupgrade -T /tmp/fw.bin || fail "校验失败：镜像与本机型不匹配，已中止"
st flash 95 "校验通过，正在刷机，请勿断电，设备将自动重启..."
sync; sleep 2
sysupgrade -v /tmp/fw.bin
fail "刷机命令未执行成功"
EOF2
chmod +x package/base-files/files/usr/bin/ecom-update
cat > package/base-files/files/usr/lib/lua/luci/controller/ecom.lua <<'LUA'
module("luci.controller.ecom", package.seeall)
function index()
entry({"admin","system","ecom_update"}, template("ecom/update"), "一键升级", 90)
entry({"admin","system","ecom_update_run"}, call("run_update")).leaf=true
entry({"admin","system","ecom_update_check"}, call("check_update")).leaf=true
entry({"admin","system","ecom_update_status"}, call("status")).leaf=true
entry({"admin","system","ecom_update_manual"}, call("run_manual")).leaf=true
end
function run_update()
luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function check_update()
luci.sys.call("/usr/bin/ecom-update check >/tmp/ecom-update.log 2>&1 &")
luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function run_manual()
local url=luci.http.formvalue("url") or ""
url=url:gsub("[^%w%-%._~:/?#@!$&'()*+,;=%[%]]","")
luci.sys.call("/usr/bin/ecom-update manual '"..url.."' >/tmp/ecom-update.log 2>&1 &")
luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function status()
local f=io.open("/tmp/ecom-update.status","r")
local s=f and f:read("*a") or "idle|0||尚未检查，先点检查最新版本"
if f then f:close() end
luci.http.prepare_content("text/plain; charset=utf-8")
luci.http.write(s)
end
LUA
cat > package/base-files/files/usr/lib/lua/luci/view/ecom/update.htm <<'HTM'
<%+header%>
<h2>一键升级</h2>
<p>先检查最新版本，再开始升级；下载、校验、刷机进度实时显示，刷机时请勿断电。</p>
<p><a class="btn" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_check')%>">检查最新版本</a>
<a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>" onclick="return confirm('开始升级？将备份配置后刷机，期间勿断电。')">开始升级</a></p>
<hr>
<h3>手动地址升级</h3>
<p>自动拉取不到、或想刷回某个旧版本时，粘贴本机型 sysupgrade 固件的完整下载地址（.bin，文件名须含本机型且为 sysupgrade）。同样会先备份配置、下载后校验，校验不过不刷机。</p>
<form method="post" action="<%=luci.dispatcher.build_url('admin/system/ecom_update_manual')%>" onsubmit="return confirm('按手动地址升级/刷回旧版本？将备份配置后刷机，期间勿断电。')">
<input type="hidden" name="token" value="<%=token%>"><p><input type="text" name="url" style="width:70%" placeholder="粘贴完整固件 URL（sysupgrade .bin）">
<input class="btn cbi-button-action" type="submit" value="按此地址升级"></p></form>
<div style="border:1px solid #ccc;height:22px;max-width:640px"><div id="ecom-bar" style="background:#4caf50;height:100%;width:0%"></div></div>
<p id="ecom-status">正在读取状态…</p>
<script>
function ecomPoll(){var x=new XMLHttpRequest();x.open('GET','<%=luci.dispatcher.build_url("admin/system/ecom_update_status")%>',true);x.onreadystatechange=function(){if(x.readyState==4&&x.status==200){var p=x.responseText.split('|');document.getElementById('ecom-status').textContent=p.slice(3).join('|')||x.responseText;document.getElementById('ecom-bar').style.width=(parseInt(p[1])||0)+'%';}};x.send();}
ecomPoll();setInterval(ecomPoll,2000);
</script>
<%+footer%>
HTM
