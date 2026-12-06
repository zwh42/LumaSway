# Alibaba Cloud support and privacy site · 阿里云支持与隐私站

The site has no application backend. It serves bilingual pages and a static product health document. The iOS app uses the same privacy source text. Reuse the Pixort ECS and Nginx where the approved Alibaba Cloud access and domain permit it. Use a separate release directory and virtual host for LumaSway.

## Preview · 预览

At the repository root, build a draft and stage it under a dedicated directory. The preview binds to a loopback port and can be viewed using an SSH tunnel. Check that the port is available on the selected server.

```sh
python3 Apps/iOS/Release/site/build.py --draft --out target/ios-release/site-draft
python3 Apps/iOS/Release/site/stage.py --site target/ios-release/site-draft \
  --root "$PWD/target/ios-release/staging/lumasway" > target/ios-release/lumasway-preview.conf
```

For ECS staging, copy the artifact and the scripts using authenticated Workbench or SSH. Generate the configuration on the server with `--root /var/www/lumasway`, verify that the preview listener is isolated, install the generated configuration as a separate Nginx fragment, and run the existing Nginx validation and reload procedure. Check from the server or through an SSH tunnel.

```sh
python3 smoke.py http://127.0.0.1:8086 --draft
```

## Production · 生产

1. Copy [contact.example.json](contact.example.json) into ignored local deployment storage. Enter the verified hostname, operator and mailbox, policy effective date, and any actual filing numbers. Set the supported domain’s DNS entry and use the existing TLS provisioning method for that hostname after checking the filing and DNS requirements. The current Nginx template expects a Let’s Encrypt certificate under `/etc/letsencrypt/live/<host>`.
2. Build production at the repository root with `python3 Apps/iOS/Release/site/build.py --config target/ios-release/contact.json --out target/ios-release/site`. Transfer the static artifact over the verified channel. On the server, `python3 stage.py --site ./site --production-host "$HOSTNAME_FOR_LUMASWAY"` stages the content and emits the LumaSway Nginx configuration. The stage command does not reload or edit Nginx.
3. Confirm the host is unique in the active Nginx configuration. Keep the previous LumaSway fragment, install the new one, run `nginx -t`, and reload. For rollback, restore the previous fragment or remove the new one on a first deployment, check `nginx -t` and reload. Keep any previous immutable release directory for rollback.
4. Verify the new origin with `python3 smoke.py "https://$HOSTNAME_FOR_LUMASWAY"` from a network that reflects the intended audience. Also recheck Pixort’s published endpoint. Attach the verified localized support/privacy URLs to the corresponding App Store Connect records and run a read-back there.

[中文上架准备](../README.zh-CN.md) · [中国大陆备案核对](../china.zh-CN.md)
