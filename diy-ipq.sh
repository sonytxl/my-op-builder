#!/bin/bash
echo "🚀 开始执行 qualcomm IPQ50xx/60XX/80xx 纯净量产版编译前置任务..."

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

# 写入合并版的 99-zz-ecom-gateway-setup 脚本
cat << "EOF" > package/base-files/files/etc/uci-defaults/99-zz-ecom-gateway-setup
#!/bin/sh

# [A] 强行夺取主机名和时区控制权（完美解决原厂 sed 替换偶发性失效问题）
uci set system.@system[0].hostname='Ecom-Gateway'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system

# [B] WiFi 不能在这里直接改 (2026-12-19 AX6 #11 实刷验证):
# boot(START=10) 里 wifi config -> kmodloader -> uci-defaults, 但 ath11k/NSS
# 无线驱动加载晚, uci-defaults 执行时 wireless 还没有 radio 段, 改了个空,
# 随后 hotplug 生成 auto/HE160 默认配置。改装一个 START=99 的一次性服务,
# 等 radio 段生成后再套用, 套用完自删。
cat > /etc/init.d/ecom-wifi <<'EOS'
#!/bin/sh /etc/rc.common
START=99
start() { boot; }
boot() {
    [ -f /etc/ecom-wifi-done ] && return
    (
        i=0
        while [ $i -lt 90 ]; do
            n=$(uci show wireless 2>/dev/null | grep -c "=wifi-device")
            [ "$n" -ge 2 ] && break
            i=$((i+1)); sleep 2
        done
        [ "$n" -ge 2 ] || exit 0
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
        wifi reload
        j=0
        while [ $j -lt 12 ] && ! iw dev 2>/dev/null | grep -q Ecom-WiFi; do sleep 5; wifi reload; j=$((j+1)); done
        iw dev 2>/dev/null | grep -q Ecom-WiFi || exit 0
        touch /etc/ecom-wifi-done
    ) &
}
EOS
chmod +x /etc/init.d/ecom-wifi
/etc/init.d/ecom-wifi enable

# [C] 功成身退，自杀销毁（保证只在刚刷机初次开机时执行一次，绝不内耗）
rm -f /etc/uci-defaults/99-zz-ecom-gateway-setup
exit 0
EOF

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

mkdir -p package/base-files/files/usr/bin
cat << "EOF2" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
REPO="sonytxl/my-op-builder"
sysupgrade -b /root/backup-$(date +%Y%m%d).tar.gz
url=$(curl -s "https://api.github.com/repos/$REPO/releases/latest" | grep browser_download_url | grep -i "ax6.*sysupgrade" | head -1 | cut -d'"' -f4)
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
