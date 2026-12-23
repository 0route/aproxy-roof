# Aproxy Roof

English | [Русский](README_ru.md)

**OpenWrt Xray Client**

A VPN client for OpenWrt routers. It takes its settings from a subscription link and routes every device on the home network through the VPN. Runs on Xray.

The subscription defines which sites go through the VPN and which go directly. If the servers are unreachable, traffic goes directly until the connection is back.

![Aproxy Roof page in the router web interface](docs/screenshot-en.png)

## Requirements

- OpenWrt 25.12
- aarch64_cortex-a53 or x86_64 CPU
- 256 MB RAM
- 65 MB of free storage
- a Remnawave subscription with Xray configs

## Install

Over SSH on the router:

```sh
wget -qO /tmp/aproxy-roof.sh https://github.com/0route/aproxy-roof/releases/latest/download/install.sh && sh /tmp/aproxy-roof.sh
```

Then open Services, Aproxy Roof in the router web interface and paste the subscription link.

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
