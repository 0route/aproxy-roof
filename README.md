# Aproxy Roof

English | [Русский](README_ru.md)

**OpenWrt Xray Client**

A VPN client for OpenWrt routers. It takes its settings from a subscription link and routes every device on the home network through the VPN. Runs on Xray or sing-box.

The subscription defines which sites go through the VPN and which go directly. If the servers are unreachable, traffic goes directly until the connection is back. You can have the internet blocked or switched to another connection instead.

![Aproxy Roof page in the router web interface](docs/overview-en.png)

## Requirements

- OpenWrt 25.12
- ARM (Cortex-A53, A72, A7, A9, A15) or x86_64 CPU. MIPS is not supported
- 256 MB RAM
- 65 MB of free storage, 33 MB on routers with NAND flash, where files are compressed
- a Remnawave subscription with Xray configs

## Install

Over SSH on the router:

```sh
apk update; apk upgrade uclient-fetch libuclient20201210
wget -qO /tmp/aproxy-roof.sh https://github.com/0route/aproxy-roof/releases/latest/download/install.sh && sh /tmp/aproxy-roof.sh
```

Then open Services, Aproxy Roof in the router web interface and paste the subscription link. You can buy a subscription at [aproxy.net](https://aproxy.net).

## Rules and settings

All of this is optional. See the Rules and Settings tabs.

![Rules tab](docs/rules-en.png)

![Settings tab](docs/settings-en.png)

**Your rules** send websites and addresses through the VPN, directly, through the provider past the direct route, or block them. They are checked from top to bottom, before the subscription rules. For YouTube, Telegram, Discord, AI and other popular services there are ready-made sets in the rule window. One entry per line:

| Entry | Matches |
|---|---|
| `youtube.com` | the website and its subdomains |
| `full:www.example.com` | this name only |
| `keyword:tube` | any name containing the word |
| `1.2.3.0/24` | addresses |
| `geosite:telegram`, `geoip:ru` | a section of the standard geosite.dat and geoip.dat |
| `mylist`, `mylist:section` | your own list |

**Routing from the subscription** is on by default, and your own rules take priority over it. Clear the checkbox to use only your rules and choose where all other traffic goes. If the subscription links to its own geosite.dat and geoip.dat, the router takes the sections for its rules from there.

**geosite and geoip sections.** The package includes games, services, websites blocked in Russia and other small sections. The router downloads large sections, and the ones for China and Iran, when your rules or the subscription need them.

**Lists** are downloaded by link: geosite.dat, geoip.dat, or plain text with one website or address per line. Only the sections used in your rules are stored on the router. Lists are updated once a week.

**Devices without VPN** go through the provider or the direct route. Rules and ad blocking do not apply to them.

**Where a website goes.** Add a website on the Rules tab to see whether it goes through the VPN, directly or is blocked, and which rule decides it.

**If the VPN is down**, the router lets traffic go directly, switches to another connection or blocks the internet. If you turn the VPN off yourself, blocking applies only to websites from “Through VPN” rules. After the router starts, traffic may go directly for a few seconds until the service is running, whichever option is chosen.

Your own rules still apply during that time. For a “Through VPN” rule you can choose separately where its websites go without the VPN: directly, through the provider or nowhere. If at least one rule closes its websites, the whole internet is closed while Xray or sing-box restarts, usually for a few seconds. If the core does not start within 30 seconds, the common option applies to all websites, because the router cannot tell them apart without it.

**If a server does not answer**, the router reconnects to it, then switches to automatic choice or another server for a while. It returns to the chosen server once that one answers. The replacement can be turned off in the settings.

**Exclude from automatic selection**: servers whose names match a pattern.

**Direct route** is the network interface that all traffic leaves through: direct traffic and connections to the VPN servers. WireGuard, AmneziaWG, OpenVPN, a second provider or any other interface set up in OpenWrt will do. If it stops responding, traffic goes through the provider until it is back. A WireGuard or AmneziaWG tunnel can be created on the page from a `.conf` file. Whatever is missing is installed automatically. AmneziaWG comes from [awg-openwrt](https://github.com/Slava-Shchipunov/awg-openwrt), and the signatures of its packages are not checked. For a server with several ports, enter the spare ones.

**DNS for direct websites**: the provider, or dnscrypt-proxy2 with encryption. When the router installs it, it sets Quad9, Cloudflare and Google servers. Your own list in `/etc/dnscrypt-proxy2/dnscrypt-proxy.toml` is left as is. If none of them answers, the provider is asked.

**Core.** Xray is the default. [sing-box-extended](https://github.com/shtorm-7/sing-box-extended) is downloaded from its GitHub releases when you select it. It needs more memory and up to 110 MB of free storage (about 45 MB on routers with NAND flash, where files are compressed). Servers with settings that sing-box does not support are skipped.

**Log** shows the service and core messages. On the info and debug levels it includes visited websites.

## Update

Run the same command to update Aproxy Roof. Settings are kept. Xray is updated from the OpenWrt repository with the button on the Aproxy Roof page. There are no automatic updates.

## Uninstall

```sh
apk del aproxy-roof
```

## Limitations

- Connections opened before the VPN was turned on stay direct until they reconnect.
- The speed test uses subscription traffic, up to 25 MB per server.

## License

[MIT](LICENSE). Terms for contributions: [CONTRIBUTING.md](CONTRIBUTING.md).

geoip.dat and geosite.dat come from the Xray-core release and have their own license.
