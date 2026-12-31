# 🚀 Ecom Gateway 固件工厂

多机型 OpenWrt / ImmortalWrt 云端编译固件，闭源 WiFi 驱动与硬件加速优先，集代理、远程维护与一键升级。MT7981 每月 2 号自动编译更新；IPQ6000 大硬盘版为正式版（main 分支 NSS 全功能，四引擎 SSRPlus(mosdns, GeoData/geosite)+Nikki+HomeProxy，Argon 主题，一键升级，含 daed 大鹅），每月2号01:47自动编译，也可手动触发。

[![最新固件下载](https://img.shields.io/badge/🚀_下载-Releases-2ea44f?style=for-the-badge&logo=github)](https://github.com/sonytxl/my-op-builder/releases)
[![编译状态](https://img.shields.io/badge/⚙️_编译-Actions-0969da?style=for-the-badge&logo=github)](https://github.com/sonytxl/my-op-builder/actions)

## 📦 机型一览

| 机型 | 芯片 | 源码 | 代理插件 | 定位 |
|---|---|---|---|---|
| MT7981（XR30 / RAX3000M / 360T7 等） | MT7981 双核 | padavanonly 24.10-6.6，闭源 mt_wifi + HNAT | HomeProxy + SSRPlus + Nikki 三擎（SSRPlus 内置 mosdns 内核，mihomo 共用） | ≤30 台设备办公室 |
| IPQ6000 大硬盘版：京东云亚瑟 AX1800PRO / 红米 AX5 JDC（魔改 1G 运存） | IPQ6000 四核 | VIKINGYFY ImmortalWrt main 分支，闭源 WiFi + NSS 全功能 | 四引擎 SSRPlus(mosdns, GeoData/geosite)+Nikki+HomeProxy+daed(大鹅)，同一时间只开一个代理插件 | 50~70 台设备；亚瑟/AX5 JDC 12M HLOS 大分区；带 SMB (Samba4)/ZeroTier/WireGuard/ttyd/DDNS/UPnP、Argon、一键升级；每月2号01:47自动编译 |
| IPQ6000 lite: 360V6 / AX5 | IPQ6000 | VIKINGYFY main f9b0ce7 | daed+SSRPlus(mosdns+xray)+Nikki(mihomo) 完整版, no Samba/HomeProxy | 360V6+AX5 完整版 |
| x86 N100 | Intel N100，4×i226-V 2.5G，8G+128G | ImmortalWrt 24.10 | Nikki + OpenClash（Smart 内核预置）+ SSRPlus（内置 mosdns 内核）+ HomeProxy + PassWall + daed 六擎 | 70+ 用户 / 大流量；电源键连按 3 次或 LuCI「一键升级」页可恢复出厂 |
| TP-Link XDR6088 | MT7986 四核，双 2.5G 口 | padavanonly 24.10-6.6，闭源 mt_wifi + HNAT | HomeProxy + SSRPlus 双擎 | 测试机，手动编译 |
| 红米 AX6（魔改 1G 运存） | IPQ8071A 四核 | VIKINGYFY ImmortalWrt，闭源 WiFi + NSS | Nikki + daed + SSRPlus 三擎 | 测试机，每月2号04:47自动编译 |

> MTK 闭源源码下 daed（eBPF）会与闭源驱动冲突，MT7981 / MT7986 不带 daed；高通 AX6 与 x86 带 daed；IPQ6000 大硬盘版为正式版，四引擎 SSRPlus(mosdns, GeoData/geosite)+Nikki+HomeProxy，含 daed(大鹅)。同一时间只开一个代理插件每月自动编译时间见下表；MT7986（XDR6088）为测试机，仅手动编译。

## ⏰ 每月自动编译（北京时间每月2号）

| 机型 | 北京时间 | UTC cron |
|---|---|---|
| MT7981 | 2号00:17 | 17 16 1 * * |
| IPQ6000大硬盘版 | 2号01:47 | 47 17 1 * * |
| ipq6000-lite | 2号03:17 | 17 19 1 * * |
| redmi-ax6 | 2号04:47 | 47 20 1 * * |
| x86 | 2号06:17 | 17 22 1 * * |

MT7986（XDR6088）不自动编译，仅手动触发；以上机型均可手动触发（workflow_dispatch）。
 
## ✨ 通用功能

- 🛡️ **远程维护**：ZeroTier、WireGuard 双保险、ttyd 终端、DDNS
- 🔄 **一键升级**：LuCI「系统 → 一键升级」，自动备份配置、按机型匹配镜像、校验后刷机（镜像经国内镜像加速下载，失败自动切直连）；IPQ /MTK/x86 全平台机型同页可粘贴完整固件 URL 按手动地址升级/刷回旧版本（校验机型文件名，防刷错机型）；x86 N100 同页可恢复出厂，电源键连按 3 次也可触发
- 🌐 **DNS**：MT7981、IPQ6000 大硬盘版正式版与 x86 的 SSRPlus 内置 mosdns 内核（无独立界面，SSRPlus 内部调用），DNS 解析方式可选 MOSDNS，配合 IPv6 流量代理双栈分流
- 🎨 **界面**：Argon 主题 + 完整中文
- 🧰 **基础**：自动重启、UPnP、Samba4（部分机型）、USB 网卡/无线网卡驱动（x86）

## ⚙️ 系统默认信息

| 项目 | 默认值 |
|---|---|
| 后台 IP | 高通 `192.168.61.1` / MTK `192.168.51.1` / x86 N100 `192.168.81.1` |
| 后台密码 | 无，首次登录后自行设置 |
| Wi-Fi | `Ecom-WiFi` / `password`，国家 CN，5G 信道 149 / HE80（仅首次开机自动应用，之后手动改动不会被覆盖） |
| 主机名 / 时区 | `Ecom-Gateway` / Asia/Shanghai |

## 📥 下载与刷机

到 [Releases](https://github.com/sonytxl/my-op-builder/releases) 按机型下载对应固件，刷机前先备份配置；保留配置升级后，Wi-Fi 与插件设置不会被默认值覆盖。

## ⚠️ 说明

- 本仓库为个人自用固件工厂，固件按自有设备与客户场景调校，不保证适配所有同名机型的硬件版本。
- 闭源驱动与硬件加速只加速直连转发；代理流量由 CPU 计算，插件选型已按各机型 CPU 余量配好。
- 刷机有风险，升级前确认镜像与机型一致（sysupgrade 校验会拦截错机型镜像）。
> **Go 工具链: 全平台统一最新版 1.27.5**。MT7981、MT7986 (XDR6088)、Redmi AX6、x86/N100 、IPQ6000 大硬盘版正式版四引擎、IPQ6000 lite 各编译 workflow（IPQ6000 大硬盘版正式版 feeds 自带 Go 1.27.5，同法锁定 Go 工具链） 均在 `feeds update -a` 后、`feeds install -a` 前, 以 sbwml/packages_lang_golang 27.x (固定提交 f6dc3b9) 替换 `feeds/packages/lang/golang`, 并 grep 校验 `GO_VERSION_MAJOR_MINOR:=1.27` 与 `GO_VERSION_PATCH:=5`。各 workflow 文件顶部简介亦注明 Go 1.27.5。
