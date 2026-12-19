#!/bin/bash
echo "N100 x86 diy..."
sed -i 's/192.168.1.1/192.168.51.1/g' package/base-files/files/bin/config_generate
mkdir -p package/base-files/files/etc/uci-defaults
cat << "EOF" > package/base-files/files/etc/uci-defaults/99-zz-ecom-gateway-setup
#!/bin/sh
uci set system.@system[0].hostname='Ecom-Gateway'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system
exit 0
EOF
cat << "EOF" > package/base-files/files/etc/uci-defaults/98-disable-proxies
#!/bin/sh
for s in nikki daed homeproxy sing-box passwall; do
    [ -x /etc/init.d/$s ] && /etc/init.d/$s disable
done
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
# 在线更新脚本: 查 GitHub 最新 Release 的 x86 镜像并 sysupgrade
mkdir -p package/base-files/files/usr/bin
cat << "EOF" > package/base-files/files/usr/bin/ecom-update
#!/bin/sh
REPO="sonytxl/my-op-builder"
echo "查询最新固件..."
url=$(curl -s "https://api.github.com/repos/$REPO/releases/latest" | grep browser_download_url | grep -i "n100.*ext4.*img.gz" | head -1 | cut -d'"' -f4)
[ -z "$url" ] && { echo "未找到 N100 固件"; exit 1; }
echo "下载: $url"
curl -L -o /tmp/fw.img.gz "$url" || exit 1
echo "开始刷机(保留配置), 请勿断电..."
sysupgrade -v /tmp/fw.img.gz
EOF
chmod +x package/base-files/files/usr/bin/ecom-update
echo "diy-x86 done"
