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
