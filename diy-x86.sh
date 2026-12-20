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
echo "开始刷机(保留配置), 请勿断电..."
sysupgrade -v /tmp/fw.img.gz
EOF
chmod +x package/base-files/files/usr/bin/ecom-update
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
end
function run_update()
 luci.sys.call("/usr/bin/ecom-update >/tmp/ecom-update.log 2>&1 &")
 luci.http.redirect(luci.dispatcher.build_url("admin/system/ecom_update"))
end
LUA
cat > package/base-files/files/usr/lib/lua/luci/view/ecom/update.htm <<'HTM'
<%+header%><h2>一键升级/备份</h2><p>自动备份配置后从 GitHub 拉取最新固件升级（镜像加速）。</p><a class="btn cbi-button-action" href="<%=luci.dispatcher.build_url('admin/system/ecom_update_run')%>">开始升级</a><%+footer%>
HTM
