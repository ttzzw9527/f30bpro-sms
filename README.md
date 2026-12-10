# F30B Pro 短信增强（esms）

给中兴 **F30B Pro（UF22，`ZTE_F30B_Pro`）** 补上网页收发短信的能力。

这类随身 WiFi 的固件（`ZTE_F30B_Pro_B8G_1C030X_T3_D8003`）里没有 `zte_isms`，后台既没有短信入口，原厂那个 `SEND_SMS` 接口也只会返回 `success` 而短信根本发不出去，`sms_data_total` 永远是空的。这个项目绕开固件那套假接口，直接走设备自带的 AT 通道：一个后台守护脚本每 5 秒轮询一次 `AT+CMGL=4` 把短信落成文件，网页读文件显示；发送则把内容编成 PDU 丢进 `/cgi-bin/tw_upload/smsout`，守护认标记提交给模组。

装完只多一个页面，**原厂后台一个字不动**。

```
http://192.168.0.1/esms.html
```

---

## 支持情况

| 项目 | 状态 |
| --- | --- |
| 中兴 F30B Pro（UF22） | ✅ 实测通过 |
| 移动卡 | ✅ 收发正常 |
| 联通卡 | ✅ 收发正常 |
| 电信卡 | ❌ 只能上网，发不出也收不到 |
| 设备内短信转发（webhook / 邮件） | ✅ 实测通过 |
| 有 `zte_isms` 的完整固件 | 用原厂短信即可，不需要本项目 |

电信卡不是配置问题。`AT+CEER` 会明确回 `CS Mobility Management, Combined EPS attach or TAU successful for EPS only, CS domain not available`——只有 EPS 没有 CS 域，短信这条路在硬件侧就是断的，别再折腾了。

---

## 前置条件

- Windows（自带 PowerShell 就行，装了 PowerShell 7 也可以）
- `platform-tools` 里的 **adb.exe**，放到本目录或上一层的 `tools\` 里，或者已经在 PATH 里
- 设备能 `adb devices` 看到，并且 `adb shell id` 是 `uid=0`

> 设备固件的 shell 是精简 busybox，`adb root` 是没用的，这条路走的是固件自带的 root 权限。

---

## 安装

**双击 `一键部署.bat`** 就行。它会自动找 adb、推文件、重挂分区、重启守护，最后逐个比对哈希。

窗口停在 `部署完成，打开 http://192.168.0.1/esms.html 即可使用。` 就成功了。

命令行里也一样：

```powershell
.\一键部署.bat
```

或者直接调脚本（参数更全）：

```powershell
cd tools
pwsh -NoProfile -File .\deploy.ps1                    # 部署 / 更新
pwsh -NoProfile -File .\deploy.ps1 -Action status     # 巡检
pwsh -NoProfile -File .\deploy.ps1 -Action restart    # 只重启守护
pwsh -NoProfile -File .\deploy.ps1 -Action uninstall -ConfirmUninstall   # 卸载
```

**电脑上连了不止一台 adb 设备**（手机也插着、开着模拟器、另一台随身 WiFi）时，脚本会先按型号自动挑 F30B；挑不出来会直接把序列号列出来让你选：

```powershell
adb devices                                        # 第一列就是序列号
.\一键部署.bat -Serial 7f7266db75203e6f
```

最省事的办法还是装的时候只插这台设备。

部署完成后打开 `http://192.168.0.1/esms.html`，手机浏览器也能用（页面是按 683 宽的设备屏做的）。

---

## 它装了什么

只有一个新增页面和它的依赖，外加一个可选的转发器：

| 文件 | 落到设备 | 作用 |
| --- | --- | --- |
| `deploy/web/esms.html` | `/etc_ro/web/esms.html` | 页面骨架 |
| `deploy/web/esms.css` | `/etc_ro/web/assets/esms.css` | 样式 |
| `deploy/web/esms.js` | `/etc_ro/web/assets/esms.js` | 交互与轮询 |
| `deploy/web/sms.js` | `/etc_ro/web/assets/sms.js` | PDU 编解码 |
| `deploy/web/fwd.html` | `/etc_ro/web/fwd.html` | 转发配置页（单文件，含样式与脚本） |
| `deploy/zwweb/smsd.sh` | `/etc_ro/zwweb/smsd.sh`（755） | 后台守护 |
| `deploy/device/smsfwd` | `/mnt/userdata/smsfwd/smsfwd`（755） | 短信转发器，可删 |
| `deploy/device/smsfwd.conf` | `/mnt/userdata/etc_rw/smsfwd.conf` | 转发配置（首次安装才写） |

不覆盖原厂的 `index.html`、`stock.html`、`f30.js`，所以出问题直接把页面删掉就干净回退。

运行时数据都在 `/tmp`，重启即清空：`sms_raw.txt`（收件箱原始 PDU）、`sms_meta.txt`（短信中心号码、条数、时间戳）、`sms_send_result.txt`（发送结果）。

---

## 三个关键设置（自己改代码时必须保留）

1. **`AT+CNMI=2,1,0,0,0`** — 第四位 `<mt>` 必须是 `1`。出厂是 `2`，表示新短信直接推给串口、不写存储；本项目是轮询而不是常驻监听串口，推过来没人接就丢了。现象是"手机发了好几条，设备一条没有"。守护启动时设一次，之后每 24 轮（约 2 分钟）再设一次。

2. **`AT+CMGF=0`** — 必须 PDU 模式，文本模式在这块模组上不可靠。

3. **发送是两段式** — 先 `AT+CMGS=<TP长度>` 等 `>` 提示，再把 PDU 加 `\x1A` 提交。中间不能并发执行别的 `at` 命令，否则输出会交织写坏；守护靠 `killall at` 之后再提交来保证这一点。

另外，设备上**只能有一个 `smsd.sh` 实例**。多开的话它们各每 5 秒抢一次串口，AT 输出会被写坏，重挂只读也会失败。

---

## 短信转发（可选，跑在设备里）

设备本身不带转发。部署时会顺手装一个 599 KB 的 `smsfwd` 到 `/mnt/userdata`，由 `smsd.sh` 在短信变化时拉起，**电脑关机、不挂服务器也能收到推送**。常驻内存实测 0.5 MB，只在有新短信时跑一遍就退出。

六路各自独立，每路一个 `enabled` 开关，可同时开：

| 渠道 | 槽位 | 必填 |
| --- | --- | --- |
| PushPlus | `target0` | `token`（`topic` 可选） |
| 企业微信群机器人 | `target1` | `url` |
| 钉钉群机器人 | `target2` | `url`（含 access_token），开了加签再填 `secret` |
| 飞书群机器人 | `target3` | `url`，开了签名再填 `secret` |
| 自定义 webhook | `target4` | `url` + `body`（可用 `{{json_text}}` 等占位符） || 邮件 | `mail` | `host/port/from/password(授权码)/to` |

改配置不用重装，也不用重启，**开网页点就行**：

```
http://192.168.0.1/fwd.html
```

短信页顶栏有「短信 / 转发」切页，美化后台在 `index.html#esms` 里也有「打开转发配置」。四路各一张卡、各有开关，钉钉和飞书那张多一个密钥框，自定义那张多一个请求体框；点「保存配置」等设备写完即生效（1–3 秒）；同一页还有「发测试推送」和「看日志」。页面走设备自带的 goahead（请求体落成 `/var/cgiXXXX`，`smsd.sh` 认标记后写配置），不需要额外服务，也不经过电脑。
日志按 128 KB 轮转一份 `.1`，重启清空，页面显示最近 200 行。只打了开关没填参数的渠道会记「跳过」，不算失败；失败重试时只重发失败过的那几路，不会把已经成功的渠道再发一遍。两个页面打开时会先要设备管理密码（页面级遮挡，不是服务器鉴权）。
也可以命令行改（备选）：

```powershell
adb pull /mnt/userdata/etc_rw/smsfwd.conf .
notepad smsfwd.conf
adb push smsfwd.conf /mnt/userdata/etc_rw/smsfwd.conf
adb shell chmod 666 /mnt/userdata/etc_rw/smsfwd.conf

cd tools
pwsh -NoProfile -File .\deploy.ps1 -Action test      # 立刻发一条测试，回显日志
```
三条容易踩的：

1. **url 必须写 `https://`**。企微、钉钉、飞书对 `http://` 一律 301 跳转，设备端跟着跳会失败（只有 PushPlus 明文可用）。
2. **首次运行不会刷屏**。`baseline=1` 把收件箱已有短信全记为已处理，只转发之后的新短信。
3. **部署不覆盖已有配置**。填好 token 之后再部署，设备上那份配置会保留；要强制覆盖先删掉它。

详细说明（渠道参数、日志含义、失败原因对照）见 [`docs/短信转发说明.md`](docs/短信转发说明.md)。
---

## 常见问题

**页面打得开，但看不到短信、发送提示失败**
守护进程没了。`tools\deploy.ps1 -Action status` 看 `pid=`，是空的就 `-Action restart`。根因通常是启动方式不对——`( /bin/sh smsd.sh & )` 后面必须再跟点命令、回读 PID，否则 adb 会话一断，进程就被回收了。

**手机发过来的短信设备收不到**
就是上面第 1 条 `<mt>` 的问题。`AT+CNMI?` 看第四位是不是 `1`。

**`部署` 报 `FAIL` 但设备上文件其实变了**
md5 对不上说明写进去的不是本地这份。常见于根分区还在 rw 状态导致的写缓存问题，重跑一次部署即可；连续失败就手动 `mount -o remount,ro /` 确认恢复只读。

**报 `more than one device/emulator`**
电脑上连着多台 adb 设备。脚本新版会自动挑型号带 `F30B`/`UF22` 的那台；如果挑不出来，用 `adb devices` 看序列号，加 `-Serial` 指定，或者干脆只插这一台。老版本没有这个参数，会直接崩在第一行 adb 命令上。

**`adb devices` 显示 `unauthorized`**
设备屏幕上可能会弹授权框，接受不到的话换根线或者先 `adb kill-server` 再连。

**装完页面是旧的**
前端静态资源带 `?v=` 参数，改了 `esms.js` 记得同步改 `esms.html` 里的版本号，否则浏览器吃缓存。

**转发一直收不到**
先 `adb shell "cat /tmp/smsfwd.log"`。最常见的三种：`没配 token`（配置里 token 空着）、`返回 301`（url 写成了 `http://`）、日志压根没新行（`smsd.sh` 里没有触发块，重跑部署）。`smsfwd -dump` 能单独验证短信解析，不推送。

**`-Action test` 报 `code=903 用户令牌不正确`**
这其实是好消息：说明设备的 DNS、TLS、出网都通，只是 PushPlus 的 token 不对。去 pushplus.plus 重新复制 token。
**电信卡**
见上面"支持情况"，别试了。

---

## 卸载

```powershell
cd tools
pwsh -NoProfile -File .\deploy.ps1 -Action uninstall -ConfirmUninstall
```

删掉页面、守护脚本和 /mnt/userdata/smsfwd 里的转发器，停掉进程，把分区挂回只读。因为是纯新增，设备会完全回到原厂状态。

手动卸也行：`kill` 掉 `smsd.sh`，然后 `rm` 掉 `/etc_ro/web/esms.html`、`/etc_ro/web/assets/esms.{css,js}`、`/etc_ro/web/assets/sms.js`、`/etc_ro/zwweb/smsd.sh`。

---

## 目录

```
.
├─ 一键部署.bat          # 双击安装
├─ .gitattributes        # 锁死 smsd.sh 的 LF 换行
├─ deploy/
│  ├─ web/               # 5 个前端文件（含 fwd.html 配置页）
│  └─ zwweb/smsd.sh      # 守护脚本
└─ tools/
   └─ deploy.ps1         # deploy / status / restart / test / uninstall
```

`.gitattributes` 不是摆设：`smsd.sh` 一旦被 Git 转成 CRLF，推到设备上 `sh` 第一行就报 `syntax error`，因为这是要直接在设备 shell 里跑的脚本，不是给 Windows 用的。

---

## 免责声明

改的是自己设备的只读分区，风险自担。**不要**在设备上执行 `reboot`、`nv set` + `AT+CFUN` 这类操作——后者实测会把模组打进零信号状态，只能彻底断电才能恢复。本项目所有操作都可逆，卸载即还原。
