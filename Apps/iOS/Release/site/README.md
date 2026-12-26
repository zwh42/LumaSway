# Support and privacy site · 支持与隐私站

The site has no application backend. It serves bilingual pages and a static product health document. The iOS app uses the same privacy source text. Reuse the Pixort ECS and Nginx where the approved Alibaba Cloud access and domain permit it. Use a separate release directory and virtual host for LumaSway.

## Preview · 预览

At the repository root, build a draft and stage it under a dedicated directory. The preview binds to a loopback port and can be viewed using an SSH tunnel. Check that the port is available on the selected server.

```sh
python3 Apps/iOS/Release/site/build.py --draft --out target/ios-release/site-draft
python3 Apps/iOS/Release/site/stage.py --site target/ios-release/site-draft \
  --root "$PWD/target/ios-release/staging/lumasway" > target/ios-release/lumasway-preview.conf
```

For ECS staging, copy the artifact and the scripts using authenticated Workbench or SSH. Generate the configuration on the server with `--root /var/www/lumasway`, verify that the preview listener is isolated, install the generated configuration as a separate Nginx fragment, and run the existing Nginx validation and reload procedure. Check from the server or through an SSH tunnel.

The staged site includes the app favicon. Privacy pages switch to the same page in the other language. The draft includes a search-indexing exclusion that is removed by the production build. / 预部署站点包含 App 图标。隐私页切换语言后仍停留在隐私页。草稿包含搜索引擎不收录设置，正式构建会移除。

```sh
python3 smoke.py http://127.0.0.1:8086 --draft
```

## Production · 生产

Use `--local-advisor-only` when building the site for the first `AppStore` binary. The site then uses the exact localized policy bundled in that configuration. / 首发 `AppStore` 构建的正式站点加上 `--local-advisor-only`，使用与签名包一致的双语隐私政策。

The studio publishes [iPhone and Mac support](https://beyondthisday.cc/en/lumasway/support/) and [privacy](https://beyondthisday.cc/en/lumasway/privacy/). Use the localized paths from the release metadata with the origin https://beyondthisday.cc. Keep the legacy HTML filenames in the compatibility build so older installs can still open them.

工作室官网的[技术支持](https://beyondthisday.cc/lumasway/support/)和[隐私政策](https://beyondthisday.cc/lumasway/privacy/)分别使用 support@beyondthisday.cc 和 privacy@beyondthisday.cc。打包使用项目配置中的工作室网址。以下命令生成兼容旧路径的页面和 IPA 校验所需的策略摘要。历史版本的手机与地址不得写入公开配置。

~~~sh
python3 Apps/iOS/Release/site/build.py --config Apps/iOS/Release/site/contact.studio.json --email-contact-only --base-path /lumasway --out target/studio-contact
python3 distribution/mac-app-store/site/build.py --site target/studio-contact
~~~

### Alibaba Cloud hosting · 阿里云托管

1. Copy the contact example into ignored local deployment storage. Enter the verified hostname, operator, public support address, telephone number and email, policy effective date, and any issued filing numbers. The Chinese and English support pages display the same public contact information. Set the supported domain’s DNS entry and use the existing TLS provisioning method for that hostname after checking the filing and DNS requirements. The current Nginx template expects a Let’s Encrypt certificate under `/etc/letsencrypt/live/<host>`. [Contact example](contact.example.json) · [Apple support URL requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)
2. Build production at the repository root with `python3 Apps/iOS/Release/site/build.py --config target/ios-release/contact.json --out target/ios-release/site`. Transfer the static artifact over the verified channel. On the server, `python3 stage.py --site ./site --production-host "$HOSTNAME_FOR_LUMASWAY"` stages the content and emits the LumaSway Nginx configuration. The stage command does not reload or edit Nginx.
3. Confirm the host is unique in the active Nginx configuration. Keep the previous LumaSway fragment, install the new one, run `nginx -t`, and reload. For rollback, restore the previous fragment or remove the new one on a first deployment, check `nginx -t` and reload. Keep any previous immutable release directory for rollback.
4. Verify the new origin with `python3 smoke.py "https://$HOSTNAME_FOR_LUMASWAY"` from a network that reflects the intended audience. Also recheck Pixort’s published endpoint. Attach the verified localized support/privacy URLs to the corresponding App Store Connect records and run a read-back there.

Before submitting a signed production build, compare its embedded support URL, app filing number, and both bundled privacy policies with the generated production site. The command checks the local site files. The HTTPS smoke test above verifies the deployed origin, including the email, address, and telephone number on both support pages.

在本机部署配置中填写已核实的域名、运营主体、公开支持邮箱、地址和电话、隐私政策生效日期及已签发的备案号。中英文支持页使用同一组公开联系方式。提交正式签名包前，将包内的支持网址、App 备案号和双语隐私政策与生成的正式站点核对。以下命令读取本地站点文件，上面的 HTTPS 检查负责验证实际发布的页面及双语联系方式。 [Apple 技术支持网址要求](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/platform-version-information)

```sh
python3 Apps/iOS/Release/verify-ipa.py target/ios-release/app-store/LumaSway.ipa \
  target/ios-release/signing-proof --production-site target/ios-release/site
```

[中文上架准备](../README.zh-CN.md) · [中国大陆备案核对](../china.zh-CN.md)
