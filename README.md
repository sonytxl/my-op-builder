# 🚀 Ecom Gateway 固件工厂

多机型 OpenWrt / ImmortalWrt 云端编译固件，闭源 WiFi 驱动与硬件加速优先，集成代理、远程维护与一键升级。每月 2 号自动编译更新，也可手动触发。

[![最新固件下载](https://img.shields.io/badge/🚀_下载-Releases-2ea44f?style=for-the-badge&logo=github)](https://github.com/sonytxl/my-op-builder/releases)
[![编译状态](https://img.shields.io/badge/⚙️_编译-Actions-0969da?style=for-the-badge&logo=github)](https://github.com/sonytxl/my-op-builder/actions)

## 📦 机型一览

| 机型 | 芯片 | 源码 | 代理插件 | 定位 |
|---|---|---|---|---|
| MT7981（XR30 / RAX3000M / 360T7 等） | MT7981 双核 | padavanonly 24.10-6.6，闭源 mt_wifi + HNAT | HomeProxy + SSRPlus 双擎 | ≤30 台设备办公室 |
| TP-Link XDR6088 | MT7986 四核，双 2.5G 口 | padavanonly 24.10-6.6，闭源 mt_wifi + HNAT | HomeProxy + SSRPlus 双擎 | 2.5G 内网 / 50 人级 |
| 红米 AX6（魔改 1G 运存） | IPQ8071A 四核 | VIKINGYFY ImmortalWrt，闭源 WiFi + NSS | Nikki + daed + SSRPlus 三擎 | 50+ 用户 |
| x86 N100 | Intel N100，4×2.5G | 官方 OpenWrt v24.10.6（与官方 opkg 源对齐） | Nikki + SSRPlus + HomeProxy + PassWall | 70+ 用户 / 大流量 |
| 京东云亚瑟 RE-SS-01 | IPQ6000 | VIKINGYFY ImmortalWrt，闭源 WiFi + NSS | 同 IPQ 家族方案 | 维护中 |
| 360v6 | IPQ6000 | VIKINGYFY ImmortalWrt，闭源 WiFi + NSS | 同 IPQ 家族方案 | 维护中 |

> MTK 闭源源码下 daed（eBPF）会与闭源驱动冲突，MT7981 / MT7986 不带 daed；只有高通 AX6 带 daed，x86 官方源版也不带。同一时间只开一个代理插件。

## ✨ 通用功能

- 🛡️ **远程维护**：cloudflared（LuCI 图形面板，填 token 即用）、WireGuard、ZeroTier、ttyd 终端、DDNS
- 🔄 **一键升级**：LuCI「系统 → 一键升级」，自动备份配置、按机型匹配镜像、校验后刷机（镜像经国内镜像加速下载，失败自动切直连）
- 🎨 **界面**：Argon 主题 + 完整中文
- 🧰 **基础**：自动重启、UPnP、Samba4（部分机型）、USB 网卡/无线网卡驱动（x86）

## ⚙️ 系统默认信息

| 项目 | 默认值 |
|---|---|
| 后台 IP | `192.168.61.1`（x86 N100 为 `192.168.51.1`） |
| 后台密码 | 无，首次登录后自行设置 |
| Wi-Fi | `Ecom-WiFi` / `password`，国家 CN，5G 信道 149 / HE80（仅首次开机自动应用，之后手动改动不会被覆盖） |
| 主机名 / 时区 | `Ecom-Gateway` / Asia/Shanghai |

## 📥 下载与刷机

到 [Releases](https://github.com/sonytxl/my-op-builder/releases) 按机型下载对应固件，刷机前先备份配置；保留配置升级后，Wi-Fi 与插件设置不会被默认值覆盖。

## ⚠️ 说明

- 本仓库为个人自用固件工厂，固件按自有设备与客户场景调校，不保证适配所有同名机型的硬件版本。
- 闭源驱动与硬件加速只加速直连转发；代理流量由 CPU 计算，插件选型已按各机型 CPU 余量配好。
- 刷机有风险，升级前确认镜像与机型一致（sysupgrade 校验会拦截错机型镜像）。
