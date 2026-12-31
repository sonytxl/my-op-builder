#!/bin/bash
echo "N100 x86 diy..."
sed -i 's/192.168.1.1/192.168.81.1/g' package/base-files/files/bin/config_generate
mkdir -p package/base-files/files/etc/uci-defaults
cat << "EOF" > package/base-files/files/etc/uci-defaults/99-zz-ecom-gateway-setup
#!/bin/sh
uci set system.@system[0].hostname='Ecom-Gateway'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system
exit 0
EOF
# 首次开机自动扩容 rootfs 到整盘
mkdir -p package/base-files/files/etc/init.d
cat << "EOF" > package/base-files/files/etc/init.d/ecom-expand
#!/bin/sh /etc/rc.common
START=99
boot() {
    rootdev=$(awk '$2=="/" {print $1}' /proc/mounts)
    disk=$(echo "$rootdev" | sed 's/p[0-9]*$//;s/[0-9]*$//')
    part=$(echo "$rootdev" | grep -o '[0-9]*$')
    [ -n "$disk" ] && [ -n "$part" ] && parted -s "$disk" resizepart "$part" 100% && resize2fs "$rootdev"
    /etc/init.d/ecom-expand disable
    rm -f /etc/init.d/ecom-expand
}
EOF
chmod +x package/base-files/files/etc/init.d/ecom-expand
mkdir -p package/base-files/files/etc/rc.d
ln -sf ../init.d/ecom-expand package/base-files/files/etc/rc.d/S99ecom-expand
# 在线更新脚本: 从 Release 列表找最新 N100 x86 镜像并 sysupgrade
mkdir -p package/base-files/files/usr/bin
cat << "EOF" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
REPO="sonytxl/my-op-builder"
echo "查询最新固件..."
url=$(curl -s "https://api.github.com/repos/$REPO/releases?per_page=30" | grep browser_download_url | grep -i "n100.*ext4.*img.gz" | head -1 | cut -d'"' -f4)
[ -z "$url" ] && { echo "未找到 N100 固件"; exit 1; }
echo "下载: $url"
curl -L -o /tmp/fw.img.gz "$url" || exit 1
sysupgrade -b /root/backup-$(date +%Y%m%d).tar.gz
echo "开始刷机(保留配置), 请勿断电..."
sysupgrade -v /tmp/fw.img.gz
EOF
chmod +x package/base-files/files/usr/bin/ecom-update

# 恢复出厂: 拉最新固件不保留配置刷机 (ext4 无 firstboot)
cat << "EOF" > package/base-files/files/usr/bin/ecom-reset
#!/bin/sh
REPO="sonytxl/my-op-builder"
url=$(curl -s "https://api.github.com/repos/$REPO/releases?per_page=30" | grep browser_download_url | grep -i "n100.*ext4.*img.gz" | head -1 | cut -d'"' -f4)
[ -z "$url" ] && { echo "未找到 N100 固件"; exit 1; }
curl -L -o /tmp/fw.img.gz "$url" || exit 1
echo "恢复出厂(不保留配置), 请勿断电..."
sysupgrade -n -v /tmp/fw.img.gz
EOF
chmod +x package/base-files/files/usr/bin/ecom-reset
# 电源键: 单按关机, 3秒内连按3次恢复出厂
mkdir -p package/base-files/files/etc/rc.button
cat << "EOF" > package/base-files/files/etc/rc.button/power
#!/bin/sh
[ "$ACTION" = "pressed" ] || exit 0
now=$(date +%s); f=/tmp/power-press
cnt=0; last=0
[ -f "$f" ] && read cnt last < "$f"
[ $((now-last)) -gt 3 ] && cnt=0
cnt=$((cnt+1)); echo "$cnt $now" > "$f"
if [ "$cnt" -ge 3 ]; then
  rm -f "$f"; logger "ecom: triple power press, factory reset"
  /usr/bin/ecom-reset >/tmp/ecom-reset.log 2>&1 &
else
  ( sleep 4; read c l < "$f" 2>/dev/null; [ "$c" = "1" ] && { rm -f "$f"; poweroff; } ) &
fi
exit 0
EOF
chmod +x package/base-files/files/etc/rc.button/power
# OpenClash Smart 内核预置 (amd64-v1)
mkdir -p package/base-files/files/etc/openclash/core
curl -fsSL --retry 3 -o /tmp/clash-smart.tar.gz https://raw.githubusercontent.com/vernesong/OpenClash/core/dev/smart/clash-linux-amd64-v1.tar.gz && tar -xzf /tmp/clash-smart.tar.gz -O > package/base-files/files/etc/openclash/core/clash_meta && chmod +x package/base-files/files/etc/openclash/core/clash_meta || echo "WARN smart core download failed"
echo "diy-x86 done"
mkdir -p package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat > package/base-files/files/usr/lib/lua/luci/controller/ecom.lua <<'LUA'
module("luci.controller.ecom", package.seeall)
function index()
 entry({"admin","system","ecom_update"}, template("ecom/update"), "一键升级", 90)
 entry({"admin","system","ecom_update_run"}, call("run_update")).leaf=true
 entry({"admin","system","ecom_reset_run"}, call("run_reset")).leaf=true
end
function run_reset()
 luci.sys.call("/usr/bin/ecom-reset >/tmp/ecom-reset.log 2>&1 &")
 luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function run_update()
 luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
 luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
LUA
cat > package/base-files/files/usr/lib/lua/luci/view/ecom/update.htm <<'HTM'
<%+header%><h2>一键升级/备份</h2><p>自动备份配置后从 GitHub 拉取最新固件升级（镜像加速）。</p><a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>">开始升级</a> <a class="btn cbi-button-negative" href="<%=luci.dispatcher.build_url('admin/system/ecom_reset_run')%>" onclick="return confirm('恢复出厂将清除全部配置，确定？')">恢复出厂</a><p>电源键连按 3 次也可恢复出厂。</p><%+footer%>
HTM
# ===== ecom-update 进度版（覆盖上方旧版：查最新版→下载进度→校验→刷机，状态写 /tmp/ecom-update.status 供 LuCI 轮询；只改升级，不动 WiFi，保留恢复出厂）=====
mkdir -p package/base-files/files/usr/bin package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
PATTERN='x86.*combined.*img'
STATUS=/tmp/ecom-update.status
MODE="$1"
VER=""
st() { printf '%s|%s|%s|%s\n' "$1" "$2" "$VER" "$3" > "$STATUS.tmp"; mv "$STATUS.tmp" "$STATUS"; echo "[$1 $2%] $3"; }
fail() { st error 0 "$1"; exit 1; }
mkdir /tmp/ecom-update.lock 2>/dev/null || { echo "升级/检查正在进行中"; exit 1; }
trap 'rm -rf /tmp/ecom-update.lock' EXIT
st check 5 "正在查询最新版本..."
curl -sL --connect-timeout 15 "https://api.github.com/repos/sonytxl/my-op-builder/releases?per_page=30" -o /tmp/ecom-releases.json || fail "查询最新版本失败（网络）"
set -- $(awk -v pat="$PATTERN" '/"tag_name":/ {gsub(/[\",]/,"",$2); tag=$2} /"size":/ {gsub(/,/,"",$2); size=$2} /"browser_download_url":/ {gsub(/"/,"",$2); if (tolower($2) ~ pat) {print tag, size, $2; exit}}' /tmp/ecom-releases.json)
[ -n "$3" ] || fail "未找到匹配本机型的最新固件"
VER="$1"; TOTAL="$2"; URL="$3"; NAME=$(basename "$URL")
if [ "$MODE" = "check" ]; then st checked 0 "最新版本 $VER：$NAME（$((TOTAL/1048576)) MB），点开始升级刷机"; exit 0; fi
st backup 10 "最新版本 $VER，正在备份配置..."
sysupgrade -b "/root/backup-$(date +%Y%m%d).tar.gz" >/dev/null 2>&1
dl() {
  rm -f /tmp/fw.img.gz
  curl -L --connect-timeout 15 -o /tmp/fw.img.gz "$1" &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    sz=$(stat -c%s /tmp/fw.img.gz 2>/dev/null || echo 0)
    pct=10; [ "$TOTAL" -gt 0 ] 2>/dev/null && pct=$((10 + sz * 70 / TOTAL))
    [ $pct -gt 80 ] && pct=80
    st download $pct "正在下载 $NAME（$((sz/1048576))/$((TOTAL/1048576)) MB）"
    sleep 2
  done
  wait $pid
}
st download 10 "正在下载 $NAME..."
dl "https://gh-proxy.com/$URL" || dl "$URL" || fail "下载失败"
[ -s /tmp/fw.img.gz ] || fail "下载文件为空"
st verify 85 "下载完成，正在校验固件..."
sha256sum /tmp/fw.img.gz
gzip -t /tmp/fw.img.gz || fail "校验失败：镜像损坏，已中止"
st flash 95 "校验通过，正在刷机，请勿断电，设备将自动重启..."
sync; sleep 2
sysupgrade -v /tmp/fw.img.gz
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
  entry({"admin","system","ecom_reset_run"}, call("run_reset")).leaf=true
end
function run_reset()
  luci.sys.call("/usr/bin/ecom-reset >/tmp/ecom-reset.log 2>&1 &")
  luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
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
<h2>一键升级/备份</h2>
<p>先检查最新版本，再开始升级；下载、校验、刷机进度实时显示，刷机时请勿断电。</p>
<p><a class="btn" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_check')%>">检查最新版本</a>
<a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>" onclick="return confirm('确认下载并刷入最新固件？')">开始升级</a>
<a class="btn cbi-button-negative" href="<%=luci.dispatcher.build_url('admin/system/ecom_reset_run')%>" onclick="return confirm('确认恢复出厂？配置将清空')">恢复出厂</a></p>
<div style="border:1px solid #ccc;height:22px;max-width:640px"><div id="ecom-bar" style="background:#2a7;height:100%;width:0%"></div></div>
<p id="ecom-status">正在读取状态…</p>
<script>
function ecomPoll(){var x=new XMLHttpRequest();x.open('GET','<%=luci.dispatcher.build_url("admin/system/ecom_update_status")%>',true);x.onreadystatechange=function(){if(x.readyState==4&&x.status==200){var p=x.responseText.split('|');var pct=parseInt(p[1])||0;document.getElementById('ecom-bar').style.width=pct+'%';document.getElementById('ecom-status').textContent='阶段：'+p[0]+' 进度：'+pct+'%'+(p[2]?' 版本：'+p[2]:'')+' '+(p[3]||'');}};x.send();}
ecomPoll();setInterval(ecomPoll,2000);
</script>
<%+footer%>
HTM
# ===== ecom-update 手动地址版（覆盖上方进度版，同步 diy-ipq.sh 已实测实现；自动升级不变，保留恢复出厂）=====
# 匹配修正：旧 PATTERN 'x86.*combined.*img' 过宽，squashfs/BIOS combined 镜像也能命中（靠资产排序侥幸先中 ext4-efi）。
# 收紧为 N100 前缀的 ext4-combined-efi.img.gz（与旧版 grep n100.*ext4.*img.gz 意图一致）；ecom-reset 同步收紧。
# 手动地址只接受 ext4-combined-efi 的 .img.gz（可无 N100 前缀），下载后 gzip -t 校验，不过不刷。
sed -i 's/ext4\.\*img/ext4-combined-efi.img/' package/base-files/files/usr/bin/ecom-reset
mkdir -p package/base-files/files/usr/bin package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
PATTERN='N100-.*-ext4-combined-efi\.img\.gz'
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
rm -f /tmp/fw.img.gz
curl -fL --connect-timeout 15 -o /tmp/fw.img.gz "$1" &
pid=$!
while kill -0 $pid 2>/dev/null; do
sz=$(stat -c%s /tmp/fw.img.gz 2>/dev/null || echo 0)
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
case "$LNAME" in *ext4-combined-efi.img.gz) ;; *) fail "手动地址无效：须为 ext4-combined-efi 的 .img.gz 固件";; esac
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
[ -s /tmp/fw.img.gz ] || fail "下载文件为空"
st verify 85 "下载完成，正在校验固件..."
sha256sum /tmp/fw.img.gz
gzip -t /tmp/fw.img.gz || fail "校验失败：镜像损坏，已中止"
st flash 95 "校验通过，正在刷机，请勿断电，设备将自动重启..."
sync; sleep 2
sysupgrade -v /tmp/fw.img.gz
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
entry({"admin","system","ecom_reset_run"}, call("run_reset")).leaf=true
end
function run_reset()
luci.sys.call("/usr/bin/ecom-reset >/tmp/ecom-reset.log 2>&1 &")
luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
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
<h2>一键升级/备份</h2>
<p>先检查最新版本，再开始升级；下载、校验、刷机进度实时显示，刷机时请勿断电。</p>
<p><a class="btn" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_check')%>">检查最新版本</a>
<a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>" onclick="return confirm('确认下载并开始升级？期间勿断电。')">开始升级</a>
<a class="btn cbi-button-negative" href="<%=luci.dispatcher.build_url('admin/system/ecom_reset_run')%>" onclick="return confirm('确认恢复出厂？将拉取最新固件不保留配置刷机。')">恢复出厂</a></p>
<hr>
<h3>手动地址升级</h3>
<p>自动拉取不到、或想刷回某个旧版本时，粘贴 ext4-combined-efi 固件的完整下载地址（.img.gz）。同样会先备份配置、下载后校验，校验不过不刷机。</p>
<form method="post" action="<%=luci.dispatcher.build_url('admin/system/ecom_update_manual')%>" onsubmit="return confirm('按手动地址升级/刷回旧版本？将备份配置后刷机，期间勿断电。')">
<input type="hidden" name="token" value="<%=token%>"><p><input type="text" name="url" style="width:70%" placeholder="粘贴完整固件 URL（ext4-combined-efi .img.gz）">
<input class="btn cbi-button-action" type="submit" value="按此地址升级"></p></form>
<div style="border:1px solid #ccc;height:22px;max-width:640px"><div id="ecom-bar" style="background:#2a7;height:100%;width:0%"></div></div>
<p id="ecom-status">正在读取状态…</p>
<script>
function ecomPoll(){var x=new XMLHttpRequest();x.open('GET','<%=luci.dispatcher.build_url("admin/system/ecom_update_status")%>',true);x.onreadystatechange=function(){if(x.readyState==4&&x.status==200){var p=x.responseText.split('|');document.getElementById('ecom-status').textContent=p.slice(3).join('|')||x.responseText;document.getElementById('ecom-bar').style.width=(parseInt(p[1])||0)+'%';}};x.send();}
ecomPoll();setInterval(ecomPoll,2000);
</script>
<%+footer%>
HTM
