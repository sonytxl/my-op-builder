#!/bin/bash
echo "🚀 开始执行 qualcomm IPQ50xx/60XX/80xx 纯净量产版编译前置任务..."
# fix ipq6000 #16 / lite #5: router-tool 003 patch Hunk FAILED, drop it
rm -f package/emortal/luci-app-router-tool/patches/003*.patch



# =====================================================================
# 🔧 修正 1：编译核心参数注入区（集权管理）
# 所有的硬改内存寻址、Ccache 缓存开关以及硬件物理层补丁在这里统一追加！
# =====================================================================
echo "📦 注入 USB 硬件驱动 (编译开关已写入各 config 种子; ax6-d 由其 workflow 注入)..."

# 🩸 架构师核心增补：强行超度高通 60xx 家族内置硬盘物理层死锁，焊死亚瑟 USB 3.0 通信硬轨
# (注：此3行参数对不带硬盘的红米AX6、360v6在内核自动精简时完全无害、自动忽略)
echo "CONFIG_PACKAGE_kmod-usb-phy-qcom-dwc3=y" >> .config
echo "CONFIG_PACKAGE_kmod-usb-roles-qcom=y" >> .config
echo "CONFIG_PACKAGE_kmod-usb-ehci=y" >> .config

# =====================================================================
# 📂 基础基建修改区
# =====================================================================
# 1. 修改默认 IP（网段对齐 192.168.61.1）
sed -i 's/192.168.1.1/192.168.61.1/g' package/base-files/files/bin/config_generate

# 2. 终极放大招：动态注入脚本，完美接管客户工作室的主机名、时区和 WiFi 
echo "🛠️ 正在写入底层硬件配置脚本 (Hostname, Timezone, WiFi)..."
mkdir -p package/base-files/files/etc/uci-defaults

# 写入仅主机名/时区的 99-zz-ecom-gateway-setup 脚本
cat << "EOF" > package/base-files/files/etc/uci-defaults/99-zz-ecom-gateway-setup
#!/bin/sh

# [A] 强行夺取主机名和时区控制权（完美解决原厂 sed 替换偶发性失效问题）
uci set system.@system[0].hostname='Ecom-Gateway'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system
rm -f /etc/uci-defaults/99-zz-ecom-gateway-setup
exit 0
EOF

# fix ipq6000 #11: overview.ut gained statusUI = ui;, router-tool 003 patch context stale
ROUTER_TOOL_PATCH="package/emortal/luci-app-router-tool/patches/003-align-overview-port-traffic-counters.patch"
OVERVIEW_UT=$(find feeds/luci -path "*admin_status/index.ut" 2>/dev/null | head -n 1)
if [ -f "$ROUTER_TOOL_PATCH" ] && [ -n "$OVERVIEW_UT" ] && grep -q "statusUI = ui;" "$OVERVIEW_UT" && ! grep -q "statusUI = ui;" "$ROUTER_TOOL_PATCH"; then
sed -i "s/@@ -62,7 +62,7 @@/@@ -62,8 +62,8 @@/" "$ROUTER_TOOL_PATCH"
perl -0pi -e "s/(L\.require\('ui'\)\.then\(function\(ui\) \{\n)/\$1 statusUI = ui;\n/" "$ROUTER_TOOL_PATCH"
echo "router-tool 003 patch adapted for statusUI"
fi
# ecom-wifi compile-time direct write to base-files; rc.d/S99 auto-triggers on first boot (no uci-defaults runtime generation)
mkdir -p package/base-files/files/etc/init.d package/base-files/files/etc/rc.d

# [B] WiFi 不能在这里直接改 (2026-12-19 AX6 #11 实刷验证):
# boot(START=10) 里 wifi config -> kmodloader -> uci-defaults, 但 ath11k/NSS
# 无线驱动加载晚, uci-defaults 执行时 wireless 还没有 radio 段, 改了个空,
# 随后 hotplug 生成 auto/HE160 默认配置。编译时直接写入 START=99 的一次性服务 (base-files/etc/init.d + rc.d/S99 链接),
# 等 radio 段生成后再套用, 套用完写 done 标记。
cat > package/base-files/files/etc/init.d/ecom-wifi <<'EOS'
#!/bin/sh /etc/rc.common
START=99
start() { boot; }
boot() {
    [ -f /etc/ecom-wifi-done ] && return
    (
    # first boot: let QCA radio/hostapd settle, then full wifi restart below
    sleep 45
        i=0
        while [ $i -lt 90 ]; do
            n=$(uci show wireless 2>/dev/null | grep -c "=wifi-device")
            [ "$n" -ge 2 ] && break
            i=$((i+1)); sleep 2
        done
        if [ "$n" -eq 0 ]; then wifi config 2>/dev/null; sleep 5; n=$(uci show wireless 2>/dev/null | grep -c "=wifi-device"); fi
    [ "$n" -ge 1 ] || exit 0
        for iface in $(uci show wireless | grep "=wifi-iface" | cut -d'.' -f2 | cut -d'=' -f1); do
            uci set wireless.${iface}.ssid='Ecom-WiFi'
            uci set wireless.${iface}.encryption='psk2'
            uci set wireless.${iface}.key='password'
            uci set wireless.${iface}.disabled='0'
        done
        for radio in $(uci show wireless | grep "=wifi-device" | cut -d'.' -f2 | cut -d'=' -f1); do
            uci set wireless.${radio}.disabled='0'
            uci set wireless.${radio}.country='CN'
            band=$(uci get wireless.${radio}.band 2>/dev/null)
            if [ "$band" = "5g" ]; then uci set wireless.${radio}.channel='149'; uci set wireless.${radio}.htmode='HE80'; fi
            if [ "$band" = "2g" ]; then uci set wireless.${radio}.channel='6'; uci set wireless.${radio}.htmode='HE40'; fi
        done
        uci commit wireless
    j=0
    while [ $j -lt 3 ]; do
      wifi down 2>/dev/null; sleep 3; wifi up 2>/dev/null
      k=0
      while [ $k -lt 6 ]; do iw dev 2>/dev/null | grep -qi "ssid Ecom-Wifi" && break; sleep 5; k=$((k+1)); done
      iw dev 2>/dev/null | grep -qi "ssid Ecom-Wifi" && break
      j=$((j+1)); sleep 10
    done
    iw dev 2>/dev/null | grep -qi "ssid Ecom-Wifi" || exit 0
    touch /etc/ecom-wifi-done
    ) &
}
EOS
chmod +x package/base-files/files/etc/init.d/ecom-wifi
ln -sf ../init.d/ecom-wifi package/base-files/files/etc/rc.d/S99ecom-wifi

echo "✅ 前置 DIY 底层注入圆满完成！"

# HomeProxy 修复: client.js 取了 hosts 纯对象, fwtool 需要 Hosts 实例(getIPHints)
HP_JS=$(find feeds package -path "*view/homeproxy/client.js" 2>/dev/null | head -1)
if [ -n "$HP_JS" ]; then
  sed -i -E 's/hosts ?= ?data\[2\]\?\.hosts/hosts=data[2]/'  "$HP_JS"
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
# fix ipq6000 #17 / lite #6: router-tool 004 patch Hunk #4 FAILED, drop 004+005
rm -f package/emortal/luci-app-router-tool/patches/004*.patch package/emortal/luci-app-router-tool/patches/005*.patch



mkdir -p package/base-files/files/usr/bin
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
REPO="sonytxl/my-op-builder"
sysupgrade -b /root/backup-$(date +%Y%m%d).tar.gz
url=$(curl -s "https://api.github.com/repos/$REPO/releases/latest" | grep browser_download_url | grep -i "$(cat /tmp/sysinfo/board_name 2>/dev/null | tr "," "_").*sysupgrade" | head -1 | cut -d'"' -f4)
[ -z "$url" ] && { echo "未找到 AX6 固件"; exit 1; }
curl -L -o /tmp/fw.bin "https://gh-proxy.com/$url" || curl -L -o /tmp/fw.bin "$url" || exit 1
sysupgrade -T /tmp/fw.bin || { echo "镜像校验失败"; exit 1; }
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
# ===== ecom-update 进度版（覆盖上方旧版：查最新版→下载进度→校验→刷机，状态写 /tmp/ecom-update.status 供 LuCI 轮询）=====
mkdir -p package/base-files/files/usr/bin package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/view/ecom
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
BOARD=$(cat /tmp/sysinfo/board_name 2>/dev/null | tr "," "_")
[ -n "$BOARD" ] || { echo board_name missing; exit 1; }
PATTERN="${BOARD}.*sysupgrade"
STATUS=/tmp/ecom-update.status
MODE="$1"
VER=""
st() { printf '%s|%s|%s|%s\n' "$1" "$2" "$VER" "$3" > "$STATUS.tmp"; mv "$STATUS.tmp" "$STATUS"; echo "[$1 $2%] $3"; }
fail() { st error 0 "$1"; exit 1; }
mkdir /tmp/ecom-update.lock 2>/dev/null || { echo "升级/检查正在进行中"; exit 1; }
trap 'rm -rf /tmp/ecom-update.lock' EXIT
if [ "$MODE" = "url" ]; then
  # 手动地址升级：贴完整固件 URL，可刷回旧版本；校验文件名含本机 board 对应的 sysupgrade 标识，防刷错机型
  URL="$2"
  case "$URL" in http://*|https://*) ;; *) fail "手动地址须为 http(s) 完整固件 URL";; esac
  NAME=$(basename "${URL%%\?*}")
  LNAME=$(echo "$NAME" | tr 'A-Z' 'a-z')
  case "$LNAME" in *.bin) ;; *) fail "手动地址须为 sysupgrade .bin 固件文件";; esac
  echo "$LNAME" | grep -q "$PATTERN" || fail "文件名与本机机型不匹配（期望含 $PATTERN），已拒绝: $NAME"
  VER="手动地址"; TOTAL=0
else
st check 5 "正在查询最新版本..."
curl -sL --connect-timeout 15 "https://api.github.com/repos/sonytxl/my-op-builder/releases?per_page=30" -o /tmp/ecom-releases.json || fail "查询最新版本失败（网络）"
set -- $(awk -v pat="$PATTERN" '/"tag_name":/ {gsub(/[\",]/,"",$2); tag=$2} /"size":/ {gsub(/,/,"",$2); size=$2} /"browser_download_url":/ {gsub(/"/,"",$2); if (tolower($2) ~ pat) {print tag, size, $2; exit}}' /tmp/ecom-releases.json)
[ -n "$3" ] || fail "未找到匹配本机型的最新固件"
VER="$1"; TOTAL="$2"; URL="$3"; NAME=$(basename "$URL")
if [ "$MODE" = "check" ]; then st checked 0 "最新版本 $VER：$NAME（$((TOTAL/1048576)) MB），点开始升级刷机"; exit 0; fi; fi
st backup 10 "最新版本 $VER，正在备份配置..."
sysupgrade -b "/root/backup-$(date +%Y%m%d).tar.gz" >/dev/null 2>&1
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
  entry({"admin","system","ecom_update_url"}, call("run_url")).leaf=true
end
function run_update()
  luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
  luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
function run_url()
  local u=luci.http.formvalue("url") or ""
  u=u:gsub("^%s+",""):gsub("%s+$","")
  luci.sys.call("/usr/bin/ecom-update url '"..u:gsub("'","'\\''").."' >/tmp/ecom-update.log 2>&1 &")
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
<p>先检查最新版本，再开始升级；也可粘贴完整固件 URL 按手动地址升级（可刷回旧版本，自动校验机型）；下载、校验、刷机进度实时显示，刷机时请勿断电。</p>
<p><a class="btn" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_check')%>">检查最新版本</a>
<a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>" onclick="return confirm('确认下载并刷入最新固件？')">开始升级</a></p>
<form method="post" action="<%=luci.dispatcher.build_url('admin/system/ecom_update_url')%>" onsubmit="return confirm('确认按手动地址下载并刷机？可刷回旧版本，保留配置。')">
<input type="hidden" name="token" value="<%=token%>"><p><input type="text" name="url" style="width:70%;max-width:640px" placeholder="手动地址：粘贴完整固件 URL（...-sysupgrade.bin，可刷回旧版本）" required>
<button class="btn cbi-button-action" type="submit">按地址升级</button></p>
</form>
<div style="border:1px solid #ccc;height:22px;max-width:640px"><div id="ecom-bar" style="background:#2a7;height:100%;width:0%"></div></div>
<p id="ecom-status">正在读取状态…</p>
<script>
function ecomPoll(){var x=new XMLHttpRequest();x.open('GET','<%=luci.dispatcher.build_url("admin/system/ecom_update_status")%>',true);x.onreadystatechange=function(){if(x.readyState==4&&x.status==200){var p=x.responseText.split('|');var pct=parseInt(p[1])||0;document.getElementById('ecom-bar').style.width=pct+'%';document.getElementById('ecom-status').textContent='阶段：'+p[0]+' 进度：'+pct+'%'+(p[2]?' 版本：'+p[2]:'')+' '+(p[3]||'');}};x.send();}
ecomPoll();setInterval(ecomPoll,2000);
</script>
<%+footer%>
HTM
